extends "res://scenes/p0/p0_outpost.gd"
## The dynamic farm's one 3D space (C-115; the owner on C-103#17: "在旧金山放一个固定3D空间入口,形式与交互都参考
## farm-dev"): farm-dev's Travel Post room (its post_office kit, post anchors, door, camera and walking;
## P0Outpost read only) with Jasmine (Market) behind the counter and Scott (Carpenter) where Sam stands. It opens from
## the map's Washington Square pin (town_entry.gd) and runs without the P0 runtime (use_runtime = false): no P0Runtime,
## P0Ui, session, online room or voice. It drives the room itself: the scene touchpad (GestureArbiter, as P0Ui's), the
## world prompts (names only, one open at a time, LOCK-07 v2) and p0_frame.
## Tapping Jasmine or her counter walks to the counter and opens her greeting, Sell her counter (LOCK-16); tapping Scott
## walks to him and opens his greeting (C-59's parcel_town.gd: the same lines, keys, save and commands). The door, or
## Back, returns to the map. Trades go through the player's own parcel save (`store`), as from the map before.
## C-191: the kit's board on the left wall (farm-dev's Fare Board, use_fee_board) is the Request Board: a facility
## (LOCK-07 v2: its icon button and `Request Board` strip, no badge), tapping it walks there and opens the board drawer
## (parcel_board.gd, through parcel_town.gd) with no greeting.
## Lock scope (C-115#9): LOCK-07 and LOCK-16 apply as on the main farm; Scott is no resident (no dialogue bar,
## LOCK-18) and the room holds two roles (LOCK-19 is for the main farm's outposts). C-191 (SEN-C-191#6): the board's
## rows are P0's UiBoardCard (E-11) with the gap on the key (LOCK-10); Jasmine's greeting and counter are unchanged.
## C-328 (SEN-C-305 §2.2): the room is shared. Signed in (the map's ApiClient with a token), it joins the dynamic farm's
## room `df-post:washington_square` (C-326, `/v1/parcels/online`, Bearer token): other players walk, sit and wear their
## outfits here through P0Online and OnlineCrowd (the nearest 8 full rigs, the rest simple), their account name over
## the head. The room's seats are the server's (dynamic_farm.json `online`): the packing stool (`seat_stool_1`), one
## player each, with its i-seat prompt (LOCK-07 v2) while it is free and the player stands. The people pill (LOCK-30,
## SEN-Q-492 R2) sits left of the place chip on the same row while the room is joined: how many are in this layer,
## the player included. Its drawer and the name card (R1 / R5, Block and Report) are SEN-C-330's; the emote ring (R4)
## comes with the emotes. Jasmine, Scott and the board still trade through the player's own parcel save. No account
## (the device stand-in, a local package): the room is the player's alone, as before.

const Town := preload("res://scenes/dynamic_farm/parcel_town.gd")
const Entry := preload("res://scenes/dynamic_farm/town_entry.gd")
## farm-dev's Union Square Travel Post (assets/p0/p0_outposts.json): its kit and anchors. The room's name (its top
## bar) is the map pin's: Washington Square Travel Post since C-115#30.
const OUTPOST_ID := "sh_post_1"
## Who stands at which npc_ anchor, by parcel_town role.
const CAST := {"npc_keeper": Town.MARKET, "npc_sam": Town.CARPENTER}
## C-191: the board's anchor and its strip's name.
const BOARD_ANCHOR := "use_fee_board"
const BOARD_NAME := "Request Board"
## The anchors a tap may take: the keeper and the counter (one, LOCK-16), Scott, the Request Board (C-191: the kit's
## Fare Board), the door. The kit's Stamp Desk is the main farm's passport and stays scenery here.
const TAPPABLE := ["npc_keeper", "use_counter", "npc_sam", BOARD_ANCHOR, "exit"]
## The top bar's second line: the city (farm-dev's chip reads `San Francisco · <place>`).
const CITY := "San Francisco"
## C-328: the dynamic farm's room for this space (C-326; assets/farm/data/dynamic_farm.json `online.rooms`).
const ROOM_ID := "df-post:washington_square"
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const ONLINE_PATH := "/parcels/online"
## The room's own seats on the kit (the packing stool), added to the kit's anchors here: P0's Travel Posts share
## post.anchors.json and list no seats, so the stool is a seat only in this room.
const SEAT_ANCHORS := "res://assets/dynamic_farm/washington_square/seats.anchors.json"
const PERSON := preload("res://assets/ui/kit_icons/count_person.svg")
## The people pill (SEN-C-327 D-819 1A / 1C): 8 left of the place chip, its icon 16.
const PILL_GAP := 8
const PILL_ICON := 16.0
const PILL_SIZE := Vector2(52, 30)   # D-819: 30 high, at least 52 wide
## Other players' name tags (D-819 图 1, C-W6): screen-fixed, 22 high on `surface/tag`, white 12 bold, 9 in at each
## side, at most 120 wide (cut with …), 6 above the head; the simple figures past the nearest 8 at 11 and 0.8 alpha.
## Only on others, never on the player. The nearer one (lower on screen) draws over the other.
const TAG_H := 22.0
const TAG_PAD := 9.0
const TAG_MAX_W := 120.0
const TAG_FONT := 12
const TAG_FONT_SIMPLE := 11
const TAG_ALPHA_SIMPLE := 0.8
const TAG_ABOVE := 6.0
## Where a head is over a crowd member's root (m): standing, seated, and the simple figure's (its head at 1.12).
const HEAD_M := 1.85
const HEAD_SEATED_M := 1.4
const HEAD_SIMPLE_M := 1.4

## store answers read() / send() for the player's parcel (parcel_farm_remote_store.gd or the local stand-in).
var store: RefCounted
var parcel_id := ""
var met_path := Town.MET_PATH
## C-328: the signed-in ApiClient the room joins with (its base_url and token); null or no token: no room.
var online_client: ApiClient
## The parcel save the last greeting saw ({} before one opened): the map reads its own on return.
var farm := {}
var town: Control

var _hud: CanvasLayer
var _pad: Control
var _markers_root: Control
var _town_root: Control
var _top: HBoxContainer
var _tags := {}       # anchor name → UiNpcNameTag
var _icons := {}      # anchor name → UiWorldIconButton
var _bars := {}       # anchor name → UiWorldNameBar
var _pending_pop := false
var _people: PanelContainer   # the people pill (C-328)
var _people_count: Label
var _player_tags_root: Control
var _player_tags := {}   # crowd member id → its name tag (PanelContainer)
var _toasts: ToastLayer

func setup(args: Dictionary) -> void:
	use_runtime = false
	super.setup({"outpost_id": OUTPOST_ID})
	outpost = outpost.duplicate(true)
	outpost["name"] = Entry.TITLE
	place_name = Entry.TITLE
	outpost["residents"] = []   # nobody else of the main farm's cast (Sigrid, Pip, Sam) stands here
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	met_path = str(args.get("met_path", Town.MET_PATH))
	outpost["seats"] = room_seats()   # the server's seats for this room (C-328): the packing stool
	var client = args.get("client", store.get("client") if store != null and "client" in store else null)
	online_client = client as ApiClient if client is ApiClient else null

## The seats of this room in the shared room table (dynamic_farm.json `online.rooms`, which the server reads too).
static func room_seats() -> Array:
	var rules = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH))
	var rooms = rules.get("online", {}).get("rooms", []) if rules is Dictionary and rules.get("online") is Dictionary else []
	for r in rooms:
		if r is Dictionary and str(r.get("id", "")) == ROOM_ID and r.get("seats") is Array: return (r.seats as Array).duplicate()
	return []

## The kit's anchors, then this room's seats (SEAT_ANCHORS) beside them.
func _build_anchors() -> void:
	super._build_anchors()
	var holder := room.get_node("Anchors") as Node3D
	for a in P0RoomAnchors.read_json(SEAT_ANCHORS).get("anchors", []):
		var m := Marker3D.new()
		m.name = str(a.name)
		m.position = P0RoomAnchors.vec(a.get("position"))
		if a.has("yaw_degrees"): m.rotation.y = deg_to_rad(float(a.yaw_degrees))
		holder.add_child(m)
		_anchors[str(a.name)] = m
		_data[str(a.name)] = a
	refresh_modules()

func _room_ready() -> void:
	super._room_ready()
	_build_hud()
	if online_client != null and online_client.token != "": go_online(online_client)

# ---------------------------------------------------------------- the shared room (C-328)
## Joins this room's layer on the dynamic farm's server as the signed-in player (the token is the identity, C-326):
## P0Online as the P0 rooms use it, only the Bearer handshake and the address differ. Reconnects as P0's do (1 / 2 / 5 s;
## the server puts a player back in the layer left within 60 s); a token the server no longer takes (4003) stops it.
func go_online(client: ApiClient) -> void:
	var o := P0Online.new()
	o.url = P0Online.ws_url(client.base_url, ONLINE_PATH)
	o.bearer = client.token
	o.appearance = OnlineAppearance.payload(Avatar.load_outfit())
	attach_room(o)
	var door := anchor_data("spawn")
	var at := P0RoomAnchors.vec(door.get("position", [0, 0, 0]))
	online.start(ROOM_ID, Vector2(at.x, at.z))

## The connection drives the crowd, the seats and the people pill (tests hand in one with a fake transport).
func attach_room(o: P0Online) -> void:
	attach_online(o)
	o.joined.connect(func(_i): _show_people())
	o.roster_changed.connect(_show_people)
	o.connection_changed.connect(func(_c): _show_people.call_deferred())   # said before the connection clears its roster

## How many are in this layer, the player included (q(289)); the pill only while joined (D-819: hidden while it
## reconnects, the room goes on alone).
func people_count() -> int:
	return online.members.size() if online != null and online.epoch > 0 else 0

func _show_people() -> void:
	if _people == null: return
	var n := people_count()
	_people.visible = n > 0
	_people_count.text = str(n)

## The layer notice and a taken seat (P0Outpost's), on the room's own toast layer: over the room, at the foot of the
## screen as P0's with no quick bar.
func room_toast(text: String, _break_at_dot := false) -> void:
	if _toasts == null: return
	_toasts.anchor_bottom(_view().y - UiTokens.SIZE_QUICK_BAR_BOTTOM - _safe_bottom())
	_toasts.show_toast(text, ToastLayer.Severity.INFO)

func _safe_bottom() -> float:
	var win := DisplayServer.window_get_size()
	if win.y <= 0: return 0.0
	var safe := DisplayServer.get_display_safe_area()
	return maxf(0.0, float(win.y - safe.end.y)) * _view().y / float(win.y)

func _process(dt: float) -> void:
	p0_frame({}, dt)

# ---------------------------------------------------------------- cast
## Jasmine and Scott at their anchors, built as P0Outpost builds its keepers (merged rig, idle, the room's long
## activity distances), in their C-59 looks; the name rides over the head as the kit's NpcNameTag (_markers_frame).
func _spawn_npcs() -> void:
	for n in CAST:
		var spot := anchor(n)
		if spot == null: continue
		var data := Town.npc(str(CAST[n]))
		var root := Node3D.new()
		root.name = "Npc_" + str(data.name)
		spot.add_child(root)
		var rig := Avatar.create_rig()
		rig.assembler = AvatarAssemblerMerged.new()
		rig.rotation.y = PI   # the rig faces +Z; the anchor's yaw is where the NPC faces
		for child in rig.get_children():
			if child is RigActivity:
				child.reduced_distance = 50
				child.sleep_distance = 80
		root.add_child(rig)
		rig.config_applied.connect(func(_c): rig.play_motion("idle"))
		rig.apply_config(OnlineAppearance.config({"version": 1, "slots": data.slots}, true))
		npcs[n] = {"id": str(CAST[n]), "name": str(data.name), "root": root}

func _tappable() -> PackedStringArray:
	var out := PackedStringArray()
	for n in super._tappable():
		if TAPPABLE.has(n) or _lone_seats().has(n): out.append(n)   # C-328: the stool, the room's seat
	return out

## Names only (LOCK-07 v2, q(62)): Jasmine and Scott their names over their heads, the door i-door + Map.
func _marker(n: String, _view: Dictionary) -> Dictionary:
	if npcs.has(n):
		return {kind = "npc", name = str(npcs[n].name), head = (npcs[n].root as Node3D).to_global(NAME_OVER_HEAD),
			talking = is_instance_valid(town) and town.who == str(npcs[n].id)}
	if n == "exit": return {kind = "facility", icon = load("res://assets/p0/icons/door.svg"), name = exit_to}
	if n == BOARD_ANCHOR: return {kind = "facility", icon = P0Logic.icon("board"), name = BOARD_NAME}
	if _lone_seats().has(n): return super._marker(n, _view)   # i-seat while free and the player stands (C-328)
	return {}

func _on_facility(n: String) -> void:
	if n == "npc_keeper" or n == "use_counter": open_town(Town.MARKET)
	elif n == BOARD_ANCHOR: open_town(Town.BOARD)
	elif npcs.has(n): open_town(str(npcs[n].id))
	elif n.begins_with("seat_"): _claim(n)   # C-328: the server holds the seat (alone: it is ours)

# ---------------------------------------------------------------- the keepers' greetings (C-59 parcel_town.gd)
## Opens `who`'s greeting over the room; the room stands still under it and the prompts step aside.
func open_town(who: String) -> void:
	if is_instance_valid(town) or _leaving or store == null or seat != "": return
	p0_joystick(Vector2.ZERO)
	(_pad.get("arb") as GestureArbiter).reset()
	town = Town.open(_town_root, who, store, parcel_id, met_path)
	town.closed.connect(_town_closed.bind(town))

func _town_closed(t: Control) -> void:
	if not t.farm.is_empty(): farm = t.farm.duplicate(true)
	if town == t: town = null

# ---------------------------------------------------------------- leaving
## The door, Back or the top bar's back: the room pops itself and the map comes back (AppRouter).
func leave() -> void:
	if _leaving: return
	super.leave()
	if not _pending_pop:
		_pending_pop = true
		_pop.call_deferred()

func _pop() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.top_instance() == self: router.pop_instance()

## Android Back: an open greeting or counter closes a layer first (as on the map); otherwise farm-dev's rule, the
## player walks out through the door.
func is_back_navigation_locked() -> bool:
	if is_instance_valid(town):
		if not town.step_back(): town.close()
		return true
	return super.is_back_navigation_locked()

func suspend() -> void:
	super.suspend()
	if _hud: _hud.hide()

func resume() -> void:
	super.resume()
	if _hud: _hud.show()

# ---------------------------------------------------------------- HUD: touchpad, prompts, top bar
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "RoomHud"
	_hud.layer = 20
	add_child(_hud)
	var root := Control.new()
	root.theme = UiKit.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)
	_pad = TouchPad.new()
	_pad.name = "TouchPad"
	_pad.set("room", self)
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_pad)
	_player_tags_root = Control.new()
	_player_tags_root.name = "PlayerTags"
	_player_tags_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_player_tags_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_player_tags_root)
	_markers_root = Control.new()
	_markers_root.name = "Prompts"
	_markers_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_markers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_markers_root)
	_top = _top_bar()
	root.add_child(_top)
	_town_root = Control.new()
	_town_root.name = "Keepers"
	_town_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_town_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_town_root)
	_toasts = ToastLayer.new()
	_toasts.name = "Toasts"
	_toasts.theme = UiKit.theme()
	root.add_child(_toasts)

## The dynamic farm's top bar (as on the parcel, C-74; C-186 / C-185 §3.3A: the farm's v3 glass): a Ø36 glass back in
## its 44 hit area and a glass capsule with the place's name over the city, at the HUD's place. No coins capsule (coins
## are only spent at the counter and the sheets).
func _top_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.theme = UiKit.theme()
	bar.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = UiTokens.SIZE_SCREEN_EDGE - (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	bar.offset_right = -UiTokens.SIZE_SCREEN_EDGE
	bar.offset_top = UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := UiGlassButton.new(null, UiGlassButton.Glyph.BACK)
	back.name = "Back"
	back.tooltip_text = "Back"
	back.pressed.connect(func(): if not is_instance_valid(town): leave())
	bar.add_child(back)
	var chip := UiGlassCapsule.new()
	chip.name = "Place"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.text = place_name
	chip.detail = CITY
	var title := chip.label()
	title.name = "Title"
	title.theme_type_variation = UiTokens.STYLE_TYPE_LABEL_ON_DARK
	chip.detail_label().name = "City"
	# Two lines trim with … by default, which leaves a label no width of its own: the room's two short lines show whole.
	title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	chip.detail_label().text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	# C-328 (LOCK-30, SEN-Q-492 R2): the people pill left of the chip on its row, 8 apart; shown while the room is joined.
	var row := HBoxContainer.new()
	row.name = "PlaceRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override(&"separation", PILL_GAP)
	row.add_child(_people_pill())
	row.add_child(chip)
	bar.add_child(row)
	return bar

## The people pill (SEN-C-327 D-819 1A / 1C): the chip's dark glass, a person 16 and the layer's count in white. Display
## only for now: its drawer (Block / Report, SEN-Q-492 R1) comes with SEN-C-330.
func _people_pill() -> PanelContainer:
	_people = PanelContainer.new()
	_people.name = "People"
	_people.theme_type_variation = UiTokens.PANEL_GLASS
	_people.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_people.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_people.visible = false
	_people.custom_minimum_size = PILL_SIZE
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
	_people.add_child(line)
	var icon := UiKit.icon(PERSON, PILL_ICON)
	icon.name = "Icon"
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.modulate = UiTokens.COLOR_TEXT_ON_DARK
	line.add_child(icon)
	_people_count = UiKit.label("", UiTokens.STYLE_TYPE_HUD_NUMBER_ON_DARK)
	_people_count.name = "Count"
	_people_count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_people_count.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	line.add_child(_people_count)
	return _people

func _room_frame(view: Dictionary, dt: float) -> void:
	super._room_frame(view, dt)
	if _markers_root != null: _markers_frame()
	if _player_tags_root != null: _player_tags_frame()

# ---------------------------------------------------------------- other players' name tags (C-328)
## Each other player's name over their head, in screen space (the crowd's own Label3D stays off here: at the room's
## camera it read a few pixels high). Hidden under a greeting, as the prompts are; gone with the player.
func _player_tags_frame() -> void:
	var shown := {}
	if crowd != null and not is_instance_valid(town):
		for e in crowd.rigs: (e.label as Label3D).visible = false
		var detailed := {}
		for e in crowd.rigs:
			if int(e.id) >= 0 and (e.root as Node3D).visible: detailed[int(e.id)] = true
		var area := Rect2(Vector2.ZERO, _view())
		for id in crowd.actors:
			var a: Dictionary = crowd.actors[id]
			if not bool(a.ready): continue
			var full := detailed.has(id)
			var lift := HEAD_SIMPLE_M if not full else (HEAD_SEATED_M if int(a.action) == OnlineCrowd.SIT_ACTION else HEAD_M)
			var p: Vector3 = a.position
			var head := crowd.to_global(Vector3(p.x, _crowd_height(int(id)) + lift, p.z))
			if cam.is_position_behind(head): continue
			var at := cam.unproject_position(head)
			if not area.has_point(at): continue
			var tag := _player_tag(int(id))
			_fill_tag(tag, player_tag_text(a.member), full)
			tag.position = Vector2(roundf(at.x - tag.size.x * 0.5), roundf(at.y - TAG_ABOVE - tag.size.y))
			shown[int(id)] = at.y
	for id in _player_tags.keys():
		var tag: Control = _player_tags[id]
		if not shown.has(id):
			tag.queue_free()
			_player_tags.erase(id)
	var order := shown.keys()
	order.sort_custom(func(x, y): return float(shown[x]) < float(shown[y]))
	for i in order.size(): _player_tags_root.move_child(_player_tags[order[i]], i)

## A name tag's words: the account name (never translated), else `Traveller` and the handle's first four (P0's).
static func player_tag_text(member: Dictionary) -> String:
	var chosen := str(member.get("name", "")).strip_edges()
	return chosen if chosen != "" else L10n.format_text("Traveller %s", str(member.get("player", "")).substr(0, 4))

func player_tag(id: int) -> Control: return _player_tags.get(id)

func _player_tag(id: int) -> PanelContainer:
	if _player_tags.has(id): return _player_tags[id]
	var tag := PanelContainer.new()
	tag.name = "PlayerTag_%d" % id
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = UiTokens.COLOR_SURFACE_TAG
	box.set_corner_radius_all(int(TAG_H * 0.5))
	box.content_margin_left = TAG_PAD
	box.content_margin_right = TAG_PAD
	box.content_margin_top = 0
	box.content_margin_bottom = 0
	box.shadow_color = UiTokens.ELEVATION_E1_COLOR
	box.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
	box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
	tag.add_theme_stylebox_override(&"panel", box)
	var label := UiKit.label("", UiTokens.STYLE_TYPE_LABEL_ON_DARK, UiTokens.COLOR_TEXT_ON_DARK)
	label.name = "Name"
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.custom_minimum_size.y = TAG_H
	tag.add_child(label)
	_player_tags_root.add_child(tag)
	_player_tags[id] = tag
	return tag

func _fill_tag(tag: PanelContainer, text: String, full: bool) -> void:
	var label := tag.get_child(0) as Label
	var size := TAG_FONT if full else TAG_FONT_SIMPLE
	if label.text == text and label.get_theme_font_size(&"font_size") == size: return
	label.text = text
	label.add_theme_font_size_override(&"font_size", size)
	var natural := label.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	label.custom_minimum_size.x = minf(ceilf(natural), TAG_MAX_W - TAG_PAD * 2.0)
	tag.modulate.a = 1.0 if full else TAG_ALPHA_SIMPLE
	tag.reset_size()

## The world prompts as P0Ui draws them for a room (P0Room._markers): an NPC's name over the head, highlighted while it
## is the one in reach; the door's i-door button, opened into its `Map` strip while it is the one in reach. While a
## greeting is up none show (P0Ui hides markers under a modal).
func _markers_frame() -> void:
	var marks := {}
	if not is_instance_valid(town):
		for n in _tappable():
			var m := _marker(n, {})
			if not m.is_empty(): marks[n] = m
	var open := card_pick(marks) if not marks.is_empty() else ""
	var area := Rect2(Vector2.ZERO, _view())
	for n in marks:
		var m: Dictionary = marks[n]
		if str(m.kind) == "npc":
			var tag: UiNpcNameTag = _tags.get(n)
			if tag == null:
				tag = UiNpcNameTag.new()
				tag.name = "Tag_" + n
				_markers_root.add_child(tag)
				_tags[n] = tag
			var head := cam.unproject_position(m.head)
			tag.visible = area.has_point(head)
			tag.text = str(m.name)
			tag.highlight = n == open
			tag.place_over(head)
			continue
		var at := _prompt_point(n)
		var bar: UiWorldNameBar = _bars.get(n)
		var icon: UiWorldIconButton = _icons.get(n)
		if icon == null:
			icon = UiWorldIconButton.new()
			icon.name = "Icon_" + n
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_markers_root.add_child(icon)
			_icons[n] = icon
			bar = UiWorldNameBar.new()
			bar.name = "Strip_" + n
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.visible = false
			_markers_root.add_child(bar)
			_bars[n] = bar
		icon.icon = m.icon
		icon.place_at(at)
		var on := area.has_point(at)
		if n == open and on and str(m.kind) != "seat":   # a seat's i-seat goes Near, never a strip (P0Room._markers)
			bar.icon = m.icon
			bar.text = str(m.name)
			bar.anchor_at(at)
			if not bar.visible:
				bar.set_openness(0.0)
				bar.visible = true
				bar.expand()
			icon.visible = false
		else:
			bar.visible = false
			icon.visible = on
	for n in _tags: if not marks.has(n): (_tags[n] as Control).visible = false
	for n in _icons:
		if not marks.has(n):
			(_icons[n] as Control).visible = false
			(_bars[n] as Control).visible = false

## Where a facility's prompt sits on screen: its badge_ point (the door's over the threshold), else over its anchor.
func _prompt_point(n: String) -> Vector2:
	var obj := P0RoomAnchors.object_of(n)
	var badge := anchor("badge_" + (obj if obj != "" else n))
	return cam.unproject_position(badge.global_position if badge else anchor(n).global_position + _hit_lift(n) * 1.1)

## The prompt under a screen point (a name tag or the door's button / strip), as P0Ui._tap_at reads them; "".
func prompt_at(screen: Vector2) -> String:
	for n in _bars: if (_bars[n] as Control).visible and (_bars[n] as UiWorldNameBar).hit_rect().has_point(screen): return n
	for n in _icons: if (_icons[n] as Control).visible and (_icons[n] as UiWorldIconButton).hit_rect().has_point(screen): return n
	for n in _tags: if (_tags[n] as Control).visible and (_tags[n] as UiNpcNameTag).hit_rect().has_point(screen): return n
	return ""

## A tap on the scene (P0Ui._tap_at for a room): a prompt walks to its own anchor; a double tap recenters; anything
## else is the room's own tap (P0Room.pick: the nearest facility to the point). Returns whether something was hit.
func tap_scene(screen: Vector2, double := false) -> bool:
	if is_instance_valid(town) or _leaving: return false
	var n := prompt_at(screen)
	if n == "": n = pick(screen)
	if n != "":
		if not _standing.is_empty(): return true   # getting up from the stool: the tap waits (P0Outpost.p0_tap)
		# C-328: a seat walks there if it is free; seated, the player gets up first (the stool's box holds no path)
		var go := func(): _go_sit(n) if _lone_seats().has(n) else walk_to(n)
		if seat != "": _stand_up(go)
		else: go.call()
		return true
	if double: p0_recenter()
	return false

## The scene band (P0Ui._TouchPad, read only): a press-and-drag is the floating joystick, a short tap picks, a double
## tap recenters, two fingers pinch; GestureArbiter keeps farm-dev's thresholds.
class TouchPad extends Control:
	var room: Node
	var arb := GestureArbiter.new(GestureArbiter.Mode.SCENE)
	func _ready() -> void: mouse_filter = Control.MOUSE_FILTER_STOP
	func _notification(what: int) -> void:
		if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
			var pinching := arb.is_pinching()
			arb.reset()
			queue_redraw()
			if room != null:
				room.p0_joystick(Vector2.ZERO)
				if pinching: room.p0_zoom_end()
	func _gui_input(e: InputEvent) -> void:
		if room == null: return
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			room.p0_zoom(0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1, get_global_transform_with_canvas() * e.position)
			room.p0_zoom_end()
			return
		for o in arb.feed(e, Time.get_ticks_msec()):
			match o.kind:
				&"joystick_move":
					room.p0_joystick(o.vector)
					queue_redraw()
				&"joystick_end":
					room.p0_joystick(Vector2.ZERO)
					queue_redraw()
				&"tap":
					if room.tap_scene(get_global_transform() * o.pos, bool(o.double)): arb.consume_tap()
				&"pinch": room.p0_zoom(o.factor, get_global_transform_with_canvas() * o.center)
				&"pinch_end": room.p0_zoom_end()
	func _draw() -> void:
		var start := arb.origin()
		var now := arb.position()
		if not arb.is_steering() or now.distance_to(start) < GestureArbiter.TAP_SLOP: return
		var radius := arb.stick_radius
		draw_circle(start, radius, Color(1, 1, 1, 0.35))
		draw_arc(start, radius, 0, TAU, 48, Color(0.37, 0.66, 0.35, 0.7), 2.0)
		var k := start + ((now - start).limit_length(radius))
		draw_circle(k, radius * 0.45, Color(0.98, 0.97, 0.94, 0.95))
		draw_circle(k, radius * 0.3, Color(0.5, 0.78, 0.42))
