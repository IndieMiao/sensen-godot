extends RefCounted
## SEN-C-623 (the owner on SEN-C-620: "金币需要常驻显示, 目前只能会农产才能看到"; design SEN-C-622 D-1649, accepted with
## its LOCK-06 reconsideration in SEN-Q-971): the farm's coins capsule everywhere one walks, off the parcel too.
##
## `Capsule` is the farm top bar's cream clay coins capsule (C-186, C-185 §3.1 A: UiClay face, the big coin 26 pressed on
## its left end, C14 extra-bold clay ink right-aligned, 32 high, at least 56 wide, "%d"), built once here for the farm
## and every space; display only (it takes no input, as on the farm). Its number rolls to a new value (MS-03).
##
## The number is the server's: every reply of the player's own parcel save (parcel_farm_remote_store.gd and the local
## stand-in, `seen`) leaves its coins here with the account it was asked for, so a sale at Jasmine's counter, a buy,
## a catch's Energy or a pizza shift's pay shows in whatever capsule is up as the reply lands, and the next space opens
## with it. A visit's store (the owner's farm) never feeds it: a visitor sees their own coins. Nothing is known before
## the first reply for the signed-in account (no home yet, signed out, another account since): the capsule stays hidden
## (no 0 shown; design SEN-C-622 §3.6).

## The coins the last reply carried, whose they are (the account and its parcel) and the save's version they came with.
class Bus extends RefCounted:
	signal changed
	var coins := -1
	var user := ""
	var parcel := ""
	var version := -1
	static var _shared: Bus

	static func shared() -> Bus:
		if _shared == null: _shared = Bus.new()
		return _shared

	## Whose saves are read now (Avatar.user_id, as the stores ask), "" without the Avatar service.
	static func user_now() -> String:
		var tree := Engine.get_main_loop() as SceneTree
		var avatar: Node = tree.root.get_node_or_null("Avatar") if tree != null else null
		return str(avatar.user_id) if avatar != null else ""

	## The coins for the account signed in now, or -1 when no reply for it has come yet.
	func coins_now() -> int:
		return coins if coins >= 0 and user == user_now() else -1

static func bus() -> Bus: return Bus.shared()

## A reply of the player's own parcel save `parcel`: its farm's coins, for `user` (whose save it was asked for; the
## account signed in now when null). Returns `result`.
static func seen(result: Dictionary, parcel: String, user: Variant = null) -> Dictionary:
	var farm = result.get("farm")
	if farm is Dictionary and (farm.get("coins") is int or farm.get("coins") is float):
		publish(int(farm.coins), current_user() if user == null else str(user), parcel, int(result.get("farm_version", -1)))
	return result

## An answer older than the one already shown for the same account and parcel (a read sent before a sale that came
## back after it) does not turn the number back; a save's version only grows.
static func publish(coins: int, user: String, parcel := "", version := -1) -> void:
	var b := bus()
	var same := b.user == user and b.parcel == parcel
	if same and version >= 0 and version < b.version: return
	if same and b.coins == coins:
		b.version = maxi(b.version, version)
		return
	b.coins = maxi(coins, 0)
	b.user = user
	b.parcel = parcel
	b.version = version if not same else maxi(b.version, version)
	b.changed.emit()

## The coins for the account signed in now, or -1 when no reply for it has come yet.
static func coins_now() -> int: return Bus.shared().coins_now()

## Whose saves are read now (Avatar.user_id, as the stores ask), "" without the Avatar service.
static func current_user() -> String: return Bus.user_now()

## Tests: nothing known.
static func forget() -> void:
	var b := bus()
	b.coins = -1
	b.user = ""
	b.parcel = ""
	b.version = -1
	b.changed.emit()

## The coins capsule. `follow`: it shows the bus (coins_now) and follows it; otherwise its owner calls show_coins (the
## own farm, from its save as the scene holds it). `allowed` is the space's own say (the map: a home); hidden without it.
class Capsule extends PanelContainer:
	var label: Label
	var icon: TextureRect
	var follow := false
	## The number's text (int → String); unset, the whole number. The farm's own bar sets C-633's coins_text (`12.8k`).
	var text_of: Callable
	var allowed := true: set = set_allowed
	var _bar: Control

	func _init(follow_bus := false) -> void:
		follow = follow_bus
		name = "Coins"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var box := UiClay.face(UiTokens.SIZE_HUD_CLAY_RADIUS)
		box.content_margin_left = 2.0
		box.content_margin_right = 10.0
		box.content_margin_top = 2.0
		box.content_margin_bottom = 2.0
		add_theme_stylebox_override(&"panel", box)
		custom_minimum_size = Vector2(56, 32)
		visible = false
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
		add_child(row)
		icon = UiKit.icon(UiArt.COIN, 26.0)
		icon.name = "Coin"
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		label = UiKit.label("0", UiTokens.STYLE_C14_XB, UiTokens.COLOR_HUD_CLAY_INK)
		label.name = "Amount"
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)

	func _ready() -> void:
		if follow:
			var b := Bus.shared()
			if not b.changed.is_connected(refresh): b.changed.connect(refresh)
			refresh()

	## Shows `coins`: rolls to it (rising pops the coin, falling flashes) once the capsule has shown a number, else sets it.
	## The whole number shown is kept apart from its text (`_coins_shown`), which `text_of` may shorten (C-633, the farm).
	func show_coins(coins: int) -> void:
		var shown := int(label.get_meta(&"_coins_shown", coins))
		if visible and shown != coins:
			if not (UiMotion.rolling(label) and int(label.get_meta(&"_roll_to", coins)) == coins):
				label.set_meta(&"_roll_to", coins)
				UiMotion.roll(label, shown, coins, show_text, icon)
		elif not UiMotion.rolling(label): show_text(coins)
		visible = allowed

	## The label reads `n` (text_of, else the whole number) and keeps it as the number shown; returns the text.
	func show_text(n: int) -> String:
		label.set_meta(&"_coins_shown", n)
		label.text = str(text_of.call(n)) if text_of.is_valid() else str(n)
		return label.text

	## A following capsule: the bus's coins for the account signed in now, hidden without them.
	func refresh() -> void:
		if not follow: return
		var coins := Bus.shared().coins_now()
		if coins < 0 or not allowed:
			visible = false
			return
		show_coins(coins)

	func set_allowed(value: bool) -> void:
		if allowed == value: return
		allowed = value
		if follow: refresh()
		elif not allowed: visible = false

	## The second row's capsule (design SEN-C-622 §3.2: the pier, the Travel Post, the cottage and its kitchen, whose
	## first row is full): under `bar` at the right, its right edge 8 from the screen's (the farm coins' line), its top
	## 4 under the bar's lowest key; it grows to the left. Add it to the bar's parent.
	func hang_under(bar: Control) -> void:
		_bar = bar
		# Both offsets set after the anchors: inside the tree, set_anchors_preset keeps the rect where it was by moving
		# offset_left to minus the parent's width, which stretched the capsule across the whole row (SEN-C-623 V-2213).
		# Equal left and right offsets leave it its minimum size, grown leftwards from the right edge.
		set_anchors_preset(Control.PRESET_TOP_RIGHT)
		grow_horizontal = Control.GROW_DIRECTION_BEGIN
		offset_left = -UiTokens.SPACE_S4
		offset_right = -UiTokens.SPACE_S4
		bar.resized.connect(place)
		bar.item_rect_changed.connect(place)
		place()

	func place() -> void:
		if _bar == null or not is_instance_valid(_bar): return
		offset_top = _bar.position.y + _bar.size.y + UiTokens.SPACE_S2
		offset_bottom = offset_top + custom_minimum_size.y
