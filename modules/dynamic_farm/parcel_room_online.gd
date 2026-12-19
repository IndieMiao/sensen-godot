extends RefCounted
## C-328: the dynamic farm's shared rooms on the client, for every 3D space that has one (Washington Square now, the
## pier with SEN-C-329). The server side is SEN-C-326 (`/v1/parcels/online`, docs/plans/C-326.md): P0's room service,
## the sign-in token as the identity, the account name in the roster. A space uses three pieces:
##
## - connection(client, room_id): a P0Online for that room — the Bearer token and the build's versionCode in the handshake
##   (no P0 headers, no account id; SEN-C-749), the saved outfit in the join. The space adds it as a child (P0Outpost.attach_online does) and
##   starts it at its door: `o.start(room_id, Vector2(x, z))`. It reconnects as P0's rooms do (1 / 2 / 5 s; the server
##   puts a player back in the layer left within 60 s) and stops for good on 4001 (another device) and 4003 (the token
##   is no longer good). Its `members` (id → {id, player, name?, seat, appearance}), `self_id`, `room` and
##   `roster_changed` are what the room's UI reads. The space's emote layer (C-394, parcel_emotes.gd Layer.attach) names
##   the fixed emotes it draws in the join, so the room sends it the others' emotes.
## - PeoplePill: the people pill (LOCK-30, SEN-Q-492 R2; SEN-C-327 D-819 1A / 1C) for the place chip's row, 8 to its
##   left: the chip's dark glass, a person 16 and how many are in this layer, the player included; shown only while
##   joined. `pressed` is its tap (SEN-C-330 opens the layer's people drawer on it).
## - NameTags: the other players' names over their heads in screen space (D-819 图 1, C-W6), fed each frame from the
##   space's OnlineCrowd. The crowd's own Label3D stays off: at a room's camera it read a few pixels high.
##
## A space with the room also leaves one hook for SEN-C-330's safety layer (Block / Report): `safety`, an object with
## pick(screen: Vector2) -> bool (a tap it took, e.g. on another player for the name card) and close() (the space is
## left). See parcel_outpost.gd (tap_scene, leave). Its drawers sit over the system's gesture bar: safe_bottom(view_h)
## (C-380), set on the layer as it is attached.

const PATH := "/parcels/online"
const PERSON := preload("res://assets/ui/kit_icons/count_person.svg")
const OnlineCrowd = preload("res://modules/net/online_crowd.gd")
## C-894: a Chinese name on a name tag where the system has no Chinese face (iOS) draws as C-888's names do.
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
## C-380: the rooms' log lines (P0Online.trace), so a roster that loses someone on a device can be read back from logcat.
const TRACE := "PARCEL_ROOM"

## A P0Online for one of the dynamic farm's rooms, signed in as `client` (its base_url and token).
static func connection(client: ApiClient) -> P0Online:
	var o := P0Online.new()
	o.url = P0Online.ws_url(client.base_url, PATH)
	o.bearer = client.token
	o.df_version = client.version   # SEN-C-749: x-df-version in the handshake
	o.appearance = OnlineAppearance.payload(Avatar.load_outfit())
	o.trace = TRACE
	return o

## C-392: a parcel's own visitor room on the server (C-390, server/src/parcels/visits.ts farmRoomId):
## `df-farm:<community>:<parcel id>`, the community the one whose datasets list `dataset` (dynamic_farm.json
## `communities`, which the server reads too); "" for a dataset no community lists or no parcel id.
const FARM_ROOM_PREFIX := "df-farm:"
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
## C-750: the rules in use (the server's when it sent them).
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")

static func farm_room(dataset: String, parcel_id: String) -> String:
	if dataset == "" or parcel_id == "": return ""
	var communities = RulesSource.raw().get("communities", [])
	for c in communities:
		if c is Dictionary and c.get("datasets") is Array and (c.datasets as Array).has(dataset):
			return FARM_ROOM_PREFIX + str(c.get("id", "")) + ":" + parcel_id
	return ""

## Whether `client` can join a room: signed in (a token). Local packages without an account stay alone.
static func can_join(client: ApiClient) -> bool:
	return client != null and client.token != ""

## How many are in the layer `o` is in, the player included (q(289)); 0 while not joined.
static func people_count(o: P0Online) -> int:
	return o.members.size() if o != null and o.epoch > 0 else 0

## C-380 (V-1345): the system's bottom inset (a gesture bar) in a room's HUD units, `view_h` high: the safety layer's
## drawers (the people drawer, the report form) keep their last row over it, in every room alike.
static func safe_bottom(view_h: float) -> float:
	return bottom_inset(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(), view_h)

static func bottom_inset(safe: Rect2i, win: Vector2i, view_h: float) -> float:
	if win.y <= 0 or safe.size.y <= 0: return 0.0
	return maxf(0.0, float(win.y - safe.end.y)) * view_h / float(win.y)

## The people pill (D-819): 30 high, at least 52 wide, the place chip's glass; hidden until a count over 0.
class PeoplePill extends PanelContainer:
	signal pressed
	const SIZE := Vector2(52, 30)
	const ICON := 16.0
	## Its tap area: 44 high (the pill is 30), as the chip row's other keys.
	const HIT := 44.0
	var count_label: Label

	func _init() -> void:
		name = "People"
		theme_type_variation = UiTokens.PANEL_GLASS
		mouse_filter = Control.MOUSE_FILTER_STOP
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		custom_minimum_size = SIZE
		visible = false
		var line := HBoxContainer.new()
		line.alignment = BoxContainer.ALIGNMENT_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
		add_child(line)
		var icon := UiKit.icon(PERSON, ICON)
		icon.name = "Icon"
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.modulate = UiTokens.COLOR_TEXT_ON_DARK
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(icon)
		count_label = UiKit.label("", UiTokens.STYLE_TYPE_HUD_NUMBER_ON_DARK)
		count_label.name = "Count"
		count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		count_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(count_label)

	func set_count(n: int) -> void:
		visible = n > 0
		count_label.text = str(n)

	func _has_point(point: Vector2) -> bool:
		var grow := maxf(0.0, (HIT - size.y) * 0.5)
		return Rect2(Vector2(0, -grow), size + Vector2(0, grow * 2.0)).has_point(point)

	func _gui_input(e: InputEvent) -> void:
		var up: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed)
		if up:
			accept_event()
			pressed.emit()

## The other players' name tags (D-819 图 1): 22 high on `surface/tag`, white 12 bold, 9 in at each side, at most 120
## wide (cut with …), 6 above the head; the simple figures past the nearest 8 at 11 and 0.8 alpha. Only on others. The
## nearer one (lower on screen) draws over the other. C-329 (C-328's V-1257: the door's `Map` strip covered a name): add it
## full rect over the space's world hints (prompts and their strips, the pier's spinner and catch line) and under its
## top bar, keys, cards and toasts, so a name is never under a hint; it takes no input, a tap goes through to the prompt.
## Call step() a frame.
class NameTags extends Control:
	const TAG_H := 22.0
	const PAD := 9.0
	const MAX_W := 120.0
	const FONT := 12
	const FONT_SIMPLE := 11
	const ALPHA_SIMPLE := 0.8
	const ABOVE := 6.0
	## Where a head is over a crowd member's root: standing, seated, and the simple figure's (its head at 1.12).
	const HEAD_M := 1.85
	const HEAD_SEATED_M := 1.4
	const HEAD_SIMPLE_M := 1.4
	## C-391 (D-819 图 1 / 4C): the farm's owner in their own farm has a small house before the name.
	const HOME_ICON := preload("res://assets/ui/icons/lucide/house.svg")
	const HOME_PX := 12.0
	const HOME_GAP := 3.0
	var tags := {}   # crowd member id → its tag (PanelContainer)
	## The owner's handle (the roster's `player`) in a farm's room; "" elsewhere.
	var home_player := ""

	func _init() -> void:
		name = "PlayerTags"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	## One frame: `crowd` (OnlineCrowd) seen through `cam`; height_of(id) is a member's root height in the crowd's space
	## (its height_of); `hidden` takes every tag down (a greeting or card is up).
	func step(crowd: Node3D, cam: Camera3D, height_of: Callable, hidden := false) -> void:
		var shown := {}
		if crowd != null and cam != null and not hidden:
			for e in crowd.rigs: (e.label as Label3D).visible = false
			var detailed := {}
			for e in crowd.rigs:
				if int(e.id) >= 0 and (e.root as Node3D).visible: detailed[int(e.id)] = true
			var area := get_viewport_rect()
			for id in crowd.actors:
				var a: Dictionary = crowd.actors[id]
				if not bool(a.ready): continue
				var full := detailed.has(id)
				var lift := HEAD_SIMPLE_M if not full else (HEAD_SEATED_M if int(a.action) == OnlineCrowd.SIT_ACTION else HEAD_M)
				var p: Vector3 = a.position
				var y := float(height_of.call(int(id))) if height_of.is_valid() else 0.0
				var head := crowd.to_global(Vector3(p.x, y + lift, p.z))
				if cam.is_position_behind(head): continue
				var at := cam.unproject_position(head)
				if not area.has_point(at): continue
				var tag := _tag(int(id))
				_fill(tag, tag_text(a.member), full, home_player != "" and str(a.member.get("player", "")) == home_player)
				tag.position = Vector2(roundf(at.x - tag.size.x * 0.5), roundf(at.y - ABOVE - tag.size.y))
				shown[int(id)] = at.y
		for id in tags.keys():
			if not shown.has(id):
				(tags[id] as Control).queue_free()
				tags.erase(id)
		var order := shown.keys()
		order.sort_custom(func(x, y): return float(shown[x]) < float(shown[y]))
		for i in order.size(): move_child(tags[order[i]], i)

	func tag(id: int) -> Control: return tags.get(id)

	## A tag's words: the account name (never translated), else `Traveller` and the handle's first four (P0's).
	static func tag_text(member: Dictionary) -> String:
		var chosen := str(member.get("name", "")).strip_edges()
		return chosen if chosen != "" else L10n.format_text("Traveller %s", str(member.get("player", "")).substr(0, 4))

	func _tag(id: int) -> PanelContainer:
		if tags.has(id): return tags[id]
		var t := PanelContainer.new()
		t.name = "PlayerTag_%d" % id
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var box := StyleBoxFlat.new()
		box.bg_color = UiTokens.COLOR_SURFACE_TAG
		box.set_corner_radius_all(int(TAG_H * 0.5))
		box.content_margin_left = PAD
		box.content_margin_right = PAD
		box.content_margin_top = 0
		box.content_margin_bottom = 0
		box.shadow_color = UiTokens.ELEVATION_E1_COLOR
		box.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
		box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
		t.add_theme_stylebox_override(&"panel", box)
		var label := UiKit.label("", UiTokens.STYLE_TYPE_LABEL_ON_DARK, UiTokens.COLOR_TEXT_ON_DARK)
		label.name = "Name"
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.custom_minimum_size.y = TAG_H
		t.add_child(label)
		add_child(t)
		tags[id] = t
		return t

	func _fill(t: PanelContainer, text: String, full: bool, home := false) -> void:
		var label := t.get_child(0) as Label
		var px := FONT if full else FONT_SIMPLE
		if label.text == text and label.get_theme_font_size(&"font_size") == px and bool(t.get_meta(&"home", false)) == home: return
		label.text = text
		ChatFont.fit_name(label, text, &"bold")   # C-894: on iOS 测试D, Noto Sans SC behind Nunito, before it is measured
		label.add_theme_font_size_override(&"font_size", px)
		var natural := label.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var lead := HOME_PX + HOME_GAP if home else 0.0
		label.custom_minimum_size.x = minf(ceilf(natural), MAX_W - PAD * 2.0 - lead)
		(t.get_theme_stylebox(&"panel") as StyleBoxFlat).content_margin_left = PAD + lead
		var icon := label.get_node_or_null(^"Home") as TextureRect
		if home and icon == null:
			icon = UiKit.icon(HOME_ICON, HOME_PX)
			icon.name = "Home"
			icon.modulate = UiTokens.COLOR_TEXT_ON_DARK
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			label.add_child(icon)
		if icon != null:
			icon.visible = home
			icon.position = Vector2(-lead, (TAG_H - HOME_PX) * 0.5)
		t.set_meta(&"home", home)
		t.modulate.a = 1.0 if full else ALPHA_SIMPLE
		t.reset_size()
