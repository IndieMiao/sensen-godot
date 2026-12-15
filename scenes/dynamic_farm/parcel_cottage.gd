extends P0Room
## Inside the player's cottage (C-224, 0.4.7): the kitchen SEN-C-220 drew (D-552, owner SEN-Q-343) as SEN-C-226 built
## it (assets/dynamic_farm/cottage_kitchen, owner SEN-Q-370). Entered from the cottage's door on the farm (its `Cottage`
## button), left by the door (`Farm`), Back or the top bar's back; the farm reads the save again when it comes back.
## The room runs without the P0 runtime (use_runtime = false, as the Travel Post room): P0Room's walking, camera, pick and
## push-in, the art's own lighting rig (cottage_view: its environment and baked lights, none of P0Room's), the room's
## HUD drawn here — the scene touchpad, the facilities' icon buttons and name strips (LOCK-07 v2), the top bar with the
## Energy chip, the Bag alone at the bottom as in P0's rooms; no action key or switch key indoors (LOCK-07).
## C-353 (SEN-C-294 R2, owner SEN-Q-462, as C-302 made the farm's): the bag is the farm's, `Items · Blueprints` tabs on its
## band; Items without the blueprints, Blueprints the farm's blueprint book page, on which nothing is placed indoors.
## C-358: the Blueprints page names its materials as the farm does (the farm's name table, `item_names`, passed in at the
## door; ParcelItems.display_name); the Items slots carry the farm's new-item dot by its rule and record (BagSeen).
## The stove is one facility with one button (SEN-Q-343, LOCK-07 复议): its strip `Stove · 1/1 free`, READY (LOCK-11)
## when a dish is done; tapping it walks to the stove and opens the kitchen (cottage_kitchen_ui.gd, LOCK-20).
## The kitchen upgrades of SEN-C-225 show when the save has them: the expanded range replaces the whole Stove node
## (C-226#10: never hidden under it, its collision would stay), the spice rack and warming cabinet stand at the room's origin.
## The rack's four jars all show (the parcel keeps no seasonings); the cabinet's plates Stock/dish_1…6 show as many dishes
## as it keeps. The cabinet is a facility (LOCK-07 v2): its button and strip `Warming Cabinet` · `2/6` (`Full`), and a tap
## walks there and opens its sheet (cabinet_sheet.gd: Eat, Take one). The rack has nothing to tap.
## SEN-C-271: with a cabinet the opening shot takes it in with the player (and the door's button when it fits), and its
## sheet pushes the camera in on it above the sheet; the button itself, its copy and the view's angles are unchanged.
## Every command goes through the player's own parcel save (`store`), as the farm's.
## SEN-C-598 (design SEN-C-597 D-1630 frames 7, 8; owner SEN-Q-964): the farm's phone button at the right, at the farm's
## height over the Bag; with the kitchen's drawer up it stands 8 over the drawer, back at the farm's height once it folds.
## The bag covers it as it covers the room's controls; the cabinet's sheet takes it away while open.

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const BagSeen = preload("res://modules/dynamic_farm/parcel_bag_seen.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
## SEN-C-816 (design SEN-C-784 v5 §2: the cottage's bag as the farm's): the Items page's Animals page.
const AnimalsPage = preload("res://scenes/dynamic_farm/bag_animals_page.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Meals = preload("res://modules/dynamic_farm/parcel_meals.gd")
const Coffee = preload("res://modules/dynamic_farm/parcel_coffee.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const KitchenUi = preload("res://scenes/dynamic_farm/cottage_kitchen_ui.gd")
const CabinetSheet = preload("res://scenes/dynamic_farm/cabinet_sheet.gd")
const Outpost = preload("res://scenes/dynamic_farm/parcel_outpost.gd")
const Book = preload("res://scenes/dynamic_farm/blueprint_book.gd")
const Thumbs = preload("res://scenes/dynamic_farm/blueprint_thumbs.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const LockCard = preload("res://scenes/dynamic_farm/lock_card.gd")
const KIT := "res://assets/dynamic_farm/cottage_kitchen/"
const STOVE := "use_stove"
## SEN-C-225: the warming cabinet's use point (its scene's marker), and the plates it shows.
const CABINET := "use_warming_cabinet"
const PLATES := 6
const JARS := 4
const CITY := "San Francisco"
## The bag's grid as the farm's (ParcelFarming.BAG_COLUMNS / BAG_MIN_SLOTS): five columns overflowed the panel (W-849).
const BAG_COLUMNS := 3
const BAG_MIN_SLOTS := 9
## C-353: the bag's pages and hero as the farm's (ParcelFarming.TAB_* / BAG_HERO).
const TAB_ITEMS := "items"
const TAB_BLUEPRINTS := "blueprints"
const TAB_TITLES := ["Items", "Blueprints"]
const BAG_HERO := UiArt.HERO_BAG
## The farm's cell (m) the blueprint pictures are drawn at when the farm does not say (FarmWalk's).
const CELL_M := 0.8

signal farm_updated(farm: Dictionary, version: int)

## store answers read() / send() for the player's parcel (parcel_farm_remote_store.gd or the local stand-in).
var store: RefCounted
var parcel_id := ""
var rules := {}
var farm := {}
var farm_version := 0
## Server time minus this device's (ms), from the last reply.
var clock_offset := 0
var kitchen: Node
var busy := false   # a command on its way

var _hud: CanvasLayer
var _ui: Control
var _pad: Control
var _markers_root: Control
var _top: HBoxContainer
## SEN-C-542: the voice team's pill and mic key on the scene's own layer (SEN-Q-871 V2).
var _voice_row: Control
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
## SEN-C-623 (design SEN-C-622 图 5 / 图 6, owner SEN-Q-971, LOCK-06): the farm's coins capsule under the top bar at the
## right, in the room and at the stove (the kitchen keeps the room's top bar), following the save's replies.
var coins: ParcelCoins.Capsule
var _energy: UiEnergyChip
var _bar: UiQuickBar
var _toast: ToastLayer
var _icons := {}
var _bars := {}
var _pots := {}      # stove → its pot node on use_stove_N
var _bag: UiModalPanel
var _bag_picked := ""
## SEN-C-818: the lock card over the bag (lock_card.gd), else null.
var lock_card: Control
var _bag_slots := {}
var _bag_line: Label
var _eat: UiCommandButton
var _pending_pop := false
var _cabinet: CabinetSheet
## SEN-C-598: the phone button (phone_key.gd).
var phone_key: Control
## C-353: the bag's page tabs, the page shown (TAB_ITEMS / TAB_BLUEPRINTS, "" while closed), the Blueprints page while
## shown, and the blueprint pictures (drawn here, at the farm's cell size `cell_m`).
var _tabs: UiPanelTabs
var bag_tab := ""
## SEN-C-641 (C-640 v3, owner SEN-Q-992; as the farm's bag): the Items page's second row `All · Seeds · Materials · Fish`,
## the page it shows ("" while closed), the rules' sorting (BagPages.categories) and whether the page shown is empty.
var _sub_tabs: UiSubTabs
## SEN-C-816: the Animals page while it shows (null otherwise) and the scroll holding it in the slots' place.
var animals_page: Control
var _animals_box: ScrollContainer
var bag_page := ""
var _bag_cats := {}
var _page_empty := false
var blueprint_page: Control
var _thumbs: Node
var cell_m := CELL_M
## C-358: the farm's item names (ParcelFarming.item_names), so the blueprint page names materials as the farm's book.
var item_names := {}
## C-358 (C-185 P-01 as the farm's bag): the items new since a bag was last opened (id -> true), dotted for this opening;
## the record is the farm's (BagSeen.PATH, per parcel), so opening either bag clears both.
var bag_fresh := {}
var bag_seen_path := BagSeen.PATH

func setup(args: Dictionary) -> void:
	use_runtime = false
	place_name = KitchenCopy.PLACE
	exit_to = KitchenCopy.DOOR
	art_scene = load(KIT + "cottage_kitchen.tscn")
	layout_path = ""
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	rules = ParcelFarm.rules()
	farm = ParcelFarm.normalize(args.get("farm", {}))
	farm_version = int(args.get("farm_version", 0))
	clock_offset = int(args.get("clock_offset", 0))
	cell_m = float(args.get("cell_m", CELL_M))
	item_names = args.get("item_names", {})
	hit_nodes = {STOVE: "Stove"}
	if Kitchen.has_upgrade(farm, "warming_cabinet"): hit_nodes[CABINET] = "WarmingCabinet"

func server_now() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0) + clock_offset

# ---------------------------------------------------------------- the art and its rig
## The art's own rig (SEN-C-226: cottage_view next to the kitchen, as its review shots): its environment and lights, its
## backdrop; P0Room's camera keeps the rig's 45° / 33° (LOCK-34) and the farm's player scale.
func _build_environment() -> void:
	var rig := (load(KIT + "cottage_view.tscn") as PackedScene).instantiate() as Node3D
	rig.name = "CottageView"
	var view_cam := rig.get_node("RoomCamera") as Camera3D
	var target := view_cam.position - view_cam.basis.z * 14.0
	layout = {"camera": {"position": [view_cam.position.x, view_cam.position.y, view_cam.position.z],
		"target": [target.x, target.y, target.z], "size": view_cam.size, "near": view_cam.near, "far": view_cam.far}}
	rig.remove_child(view_cam)
	view_cam.free()
	add_child(rig)
	world_env = rig.get_node("Day") as WorldEnvironment
	environment = world_env.environment

## The rig's lights only (P0Room's sun would light the baked room twice).
func _build_lights() -> void: pass

func _build_camera() -> void:
	super._build_camera()
	for c in cam.get_children(): if c is MeshInstance3D: (c as MeshInstance3D).visible = false   # the rig has its backdrop

## The kitchen upgrades the save has (SEN-C-225), before the walkable floor is read: the range for the hearth, the rack
## and the cabinet at the room's origin.
func _dress_art() -> void:
	if Kitchen.has_upgrade(farm, "extension"):
		var old := art.get_node_or_null("Stove")
		if old:
			art.remove_child(old)
			old.free()
		var wing := (load(KIT + "range.tscn") as PackedScene).instantiate()
		wing.name = "Stove"
		art.add_child(wing)
	if Kitchen.has_upgrade(farm, "spice_rack"):
		var rack := (load(KIT + "spice_rack.tscn") as PackedScene).instantiate()
		rack.name = "SpiceRack"
		art.add_child(rack)
	if Kitchen.has_upgrade(farm, "warming_cabinet"):
		var cabinet := (load(KIT + "warming_cabinet.tscn") as PackedScene).instantiate()
		cabinet.name = "WarmingCabinet"
		art.add_child(cabinet)
	sync_stock()

## The anchors the art carries (its Anchors node; the stove's pot and camera points under Stove): the door, the stove's
## button and stand, a pot and camera point for each burner. The stove is one facility (`use_stove`, SEN-Q-343).
func _build_anchors() -> void:
	var holder := Node3D.new()
	holder.name = "Anchors"
	room.add_child(holder)
	var inv := art.global_transform.affine_inverse()
	var put := func(n: String, node: Node3D, yaw: float) -> void:
		var m := Marker3D.new()
		m.name = n
		m.position = inv * node.global_position
		holder.add_child(m)
		_anchors[n] = m
		_data[n] = {"name": n, "yaw_degrees": yaw}
	for a in art.get_node("Anchors").get_children():
		var yaw := rad_to_deg((a as Node3D).rotation.y)
		put.call(str(a.name), a as Node3D, 180.0 if str(a.name) == "spawn" else yaw)
	put.call(STOVE, art.get_node("Anchors/badge_stove"), 0.0)
	var cabinet := art.get_node_or_null("WarmingCabinet/" + CABINET) as Node3D
	if cabinet: put.call(CABINET, cabinet, 90.0)
	var stove := art.get_node("Stove")
	for i in range(1, Kitchen.MAX_STOVES + 1):
		var spot := stove.get_node_or_null("use_stove_%d" % i) as Node3D
		var shot := stove.get_node_or_null("cam_stove_%d" % i) as Node3D
		if spot: put.call("pot_%d" % i, spot, 0.0)
		if shot: put.call("cam_stove_%d" % i, shot, 0.0)

func _tappable() -> PackedStringArray:
	return PackedStringArray([STOVE, CABINET, "exit"] if has_cabinet() else [STOVE, "exit"])

## Whether the warming cabinet stands in this room (it was built before the room opened: SEN-C-225 buys at Scott's).
func has_cabinet() -> bool: return art != null and art.get_node_or_null("WarmingCabinet") != null

## SEN-C-271 ①: the opening shot takes in the warming cabinet with the player at the door (V-932: at the left wall's front
## it stood off a 1080×2400 screen until the player reached the stove): its button's point and the cabinet's foot, as an
## outpost's keeper (P0Room.opening_focus). Without one the opening stays on the player.
func opening_subjects() -> Array:
	if not has_cabinet(): return []
	var at := anchor(CABINET).global_position
	return [[at, Vector3(at.x, room.position.y + floor_y, at.z)]]

## …and the door's button the player came in by, when it fits with them (else the cabinet comes first).
func opening_extras() -> Array:
	if not has_cabinet(): return []
	var door := anchor("badge_exit")
	return [door.global_position] if door else []

func _room_ready() -> void:
	_build_hud()
	kitchen = KitchenUi.new(self)
	kitchen.name = "Kitchen"
	add_child(kitchen)
	sync_pots()

func _process(dt: float) -> void:
	p0_frame({}, dt)
	if _energy != null: _refresh_energy()
	if phone_key != null: phone_key.visible = _cabinet == null

func _on_facility(n: String) -> void:
	if n == STOVE: kitchen.open()
	elif n == CABINET: open_cabinet()

# ---------------------------------------------------------------- the save
## Sends one command for this parcel; the reply's farm is adopted (or the refusal's: the save as it is). Returns the
## store's reply. While one is on its way the next waits for it (`busy`).
func send(command: Dictionary) -> Dictionary:
	while busy: await get_tree().process_frame
	busy = true
	var result: Dictionary = await store.send(farm_version, [command])
	busy = false
	adopt(result)
	return result

func adopt(result: Dictionary) -> void:
	if result.get("farm") is Dictionary:
		var read := ParcelFarm.normalize(result.farm)
		if not read.is_empty():
			# SEN-C-797 (R2): a Cooking level that gives a gift says so once (`Cooking Lv18 · +5 Egg, +5 Milk`), as on the farm.
			if not farm.is_empty() and _toast != null:
				for up: Dictionary in Skills.level_ups(rules, farm, read, item_names):
					_toast.show_toast(Skills.level_up_line(up, item_name), ToastLayer.Severity.SUCCESS)
			farm = read
			farm_version = int(result.get("farm_version", farm_version))
	if result.has("server_time"): clock_offset = int(result.server_time) - int(Time.get_unix_time_from_system() * 1000.0)
	sync_pots()
	sync_stock()
	if _bag != null: _draw_bag()
	# SEN-C-816: a new save redraws the Animals page, unless an animal is in hand or its command is out.
	if animals_page != null and is_instance_valid(animals_page) and animals_page.pending.is_empty() and animals_page.lifted.is_empty():
		animals_page.refresh(animals_model())
	if _cabinet != null: _cabinet.refresh(farm)
	farm_updated.emit(farm, farm_version)

## Pots on the burners that cook (the C-226 cooking pot on use_stove_N); the hearth's kettle steps aside while its burner
## cooks (C-226#10).
func sync_pots() -> void:
	var stove := art.get_node_or_null("Stove")
	if stove == null: return
	var cooking := {}
	for p: Dictionary in Kitchen.kitchen(farm).pots: cooking[int(p.stove)] = true
	for i in range(1, Kitchen.MAX_STOVES + 1):
		var spot := stove.get_node_or_null("use_stove_%d" % i) as Node3D
		if spot == null: continue
		var pot: Node3D = _pots.get(i)
		if cooking.has(i) and pot == null:
			pot = (load(KIT + "cooking_pot.tscn") as PackedScene).instantiate()
			pot.name = "CookingPot"
			spot.add_child(pot)
			_pots[i] = pot
		elif not cooking.has(i) and pot != null:
			pot.queue_free()
			_pots.erase(i)
	var kettle := stove.get_node_or_null("kettle") as Node3D
	if kettle: kettle.visible = not cooking.has(1)

## SEN-C-225: the cabinet's plates (Stock/dish_1…6) as many as the dishes it keeps; the rack's jars (Stock/jar_1…4, hidden
## in the art) all show, as the parcel keeps no seasoning stock.
func sync_stock() -> void:
	if art == null: return
	var jars := art.get_node_or_null("SpiceRack/Stock")
	if jars != null:
		for i in range(1, JARS + 1):
			var jar := jars.get_node_or_null("jar_%d" % i) as Node3D
			if jar: jar.visible = true
	var stock := art.get_node_or_null("WarmingCabinet/Stock")
	if stock == null: return
	var shown := mini(Kitchen.cabinet_count(farm), PLATES)
	for i in range(1, PLATES + 1):
		var plate := stock.get_node_or_null("dish_%d" % i) as Node3D
		if plate: plate.visible = i <= shown

## The pot node on burner `stove`, or null.
func pot_node(stove: int) -> Node3D: return _pots.get(stove)

## How many burners the save's kitchen has (1, 2 with the extension).
func stove_count() -> int:
	return Kitchen.stove_count(rules.kitchen, farm) if not rules.get("kitchen", {}).is_empty() else 1

# ---------------------------------------------------------------- prompts
## The stove and the door, LOCK-07 v2: the stove's strip `Stove · n/N free` (SEN-Q-343) with READY on it when a dish is
## done (LOCK-11), the door's `Farm`.
func _marker(n: String, _view: Dictionary) -> Dictionary:
	if n == "exit": return {kind = "facility", icon = load("res://assets/p0/icons/door.svg"), name = exit_to}
	if n == CABINET:
		var cap := Kitchen.cabinet_cap(rules.get("kitchen", {}), farm)
		var have := Kitchen.cabinet_count(farm)
		return {kind = "facility", icon = load("res://assets/p0/icons/cabinet.svg"), name = KitchenCopy.CABINET,
			fact = KitchenCopy.CABINET_FULL if have >= cap else "%d/%d" % [have, cap]}
	if n != STOVE: return {}
	var total := stove_count()
	var free: int = total - (Kitchen.kitchen(farm).pots as Array).size()
	var ready := false
	for p: Dictionary in Kitchen.kitchen(farm).pots:
		if int(p.ready_at) <= server_now(): ready = true
	return {kind = "facility", icon = load("res://assets/p0/icons/stove.svg"), name = KitchenCopy.STOVE,
		fact = "%d/%d free" % [maxi(0, free), total], status = UiStatusBadge.State.READY if ready else -1}

func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "RoomHud"
	_hud.layer = 20
	add_child(_hud)
	_ui = Control.new()
	_ui.theme = UiKit.theme()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud.add_child(_ui)
	_pad = Outpost.TouchPad.new()
	_pad.name = "TouchPad"
	_pad.set("room", self)
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(_pad)
	_markers_root = Control.new()
	_markers_root.name = "Prompts"
	_markers_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_markers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(_markers_root)
	_top = _top_bar()
	_ui.add_child(_top)
	coins = ParcelCoins.Capsule.new(true)
	_ui.add_child(coins)
	coins.hang_under(_top)
	# The farm handed in is the save as the parcel last had it (its reply already reached the capsule); the local
	# stand-in or a test may hand one in that no reply carried.
	if ParcelCoins.coins_now() < 0 and not farm.is_empty():
		ParcelCoins.publish(int(farm.get("coins", 0)), ParcelCoins.current_user(), parcel_id, farm_version)
	# SEN-C-542 (SEN-Q-871 V2, LOCK-06 kept): in a team, the team pill and mic key under the top bar at the right (under
	# SEN-C-623's coins capsule while it shows), on the scene's layer; the pill opens the Friends page over the room.
	_voice_row = VoiceUi.SceneRow.new(VoiceTeam.service(), _top, [coins])
	_voice_row.connect(&"team_pressed", func(): _voice_row.call("open_team"))
	_ui.add_child(_voice_row)
	_bar = UiQuickBar.new(true)
	_bar.name = "QuickBar"
	_bar.bag_icon = UiArt.bag_end()
	_bar.bag_only = true
	_bar.bag_requested.connect(open_bag)
	_bar.close_requested.connect(close_bag)
	_ui.add_child(_bar)
	_place_bar()
	phone_key = PhoneKey.new()
	phone_key.yield_top = drawer_top
	phone_key.home_tip = "" # the cottage stands on the farm: no line to send the player there
	_ui.add_child(phone_key)
	phone_key.place_tip(_top.offset_top + _top.get_combined_minimum_size().y + UiTokens.SPACE_S5,
		[_top, coins, _voice_row.call("toast_below")])   # SEN-C-661 under the coins capsule; SEN-C-542 (3C) under the team row
	phone_key.show_save(parcel_id, farm, server_now())
	farm_updated.connect(func(f: Dictionary, _v: int): phone_key.show_save(parcel_id, f, server_now()))
	_toast = ToastLayer.new()
	_toast.name = "Toast"
	_ui.add_child(_toast)
	_toast.anchor_above(_bar)

## The overlay layer the kitchen draws on (under the toast).
func ui_layer() -> Control: return _ui

## SEN-C-598 (D-1630 §1.4): the kitchen drawer's top edge while it is up (as the pot card reads it), which the phone button
## stays 8 over; INF without it.
func drawer_top() -> float:
	var d = kitchen.drawer if kitchen != null else null
	if not is_instance_valid(d): return INF
	return _ui.size.y - float(d.height) - float(d.safe_bottom)

func toast(text: String) -> void:
	if _toast: _toast.show_toast(text, ToastLayer.Severity.INFO)
	if _toast and _toast.get_parent() == _ui: _ui.move_child(_toast, -1)

## The bottom controls' top (px from the bottom), for the kitchen's drawer to sit over.
func bar_top() -> float: return UiTokens.SIZE_QUICK_BAR_BOTTOM + UiTokens.SIZE_QUICK_BAR_H + _safe_bottom()

func _safe_bottom() -> float:
	if not (OS.has_feature("android") or OS.has_feature("ios")) or not is_inside_tree(): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(), _view(), 0.0).w

func _place_bar() -> void:
	var bottom := UiTokens.SIZE_QUICK_BAR_BOTTOM + _safe_bottom()
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bar.offset_left = UiTokens.SIZE_QUICK_BAR_X
	_bar.offset_right = UiTokens.SIZE_QUICK_BAR_X + UiTokens.SIZE_QUICK_BAR_W
	_bar.offset_bottom = -bottom
	_bar.offset_top = -bottom - UiTokens.SIZE_QUICK_BAR_H

## Shows or hides the room's own controls (the kitchen takes the screen while pushed in: LOCK-20).
func set_room_controls(shown: bool) -> void:
	if _bar: _bar.visible = shown
	if _markers_root: _markers_root.visible = shown
	if _pad: _pad.mouse_filter = Control.MOUSE_FILTER_STOP if shown else Control.MOUSE_FILTER_IGNORE

## The top bar as the Travel Post's (C-186 glass): back, the place's name over the city, and the parcel's Energy chip
## (eating gives Energy in here).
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
	back.pressed.connect(func(): if not is_back_navigation_locked(): pass)
	bar.add_child(back)
	var chip := UiGlassCapsule.new()
	chip.name = "Place"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.text = place_name
	chip.detail = CITY
	chip.label().theme_type_variation = UiTokens.STYLE_TYPE_LABEL_ON_DARK
	chip.label().text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	chip.detail_label().text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	bar.add_child(chip)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(gap)
	_energy = UiEnergyChip.new(true)
	_energy.name = "Energy"
	_energy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(_energy)
	return bar

## The Energy chip from the save, settled to now (as the farm's).
func _refresh_energy() -> void:
	if farm.is_empty() or rules.is_empty(): return
	var now := server_now()
	var probe := farm.duplicate(true)
	var e := ParcelFarm.settle_energy(rules, probe, now)
	var top := ParcelFarm.max_energy(rules, probe)
	var next = ParcelFarm.next_tick_in(rules, probe, now)
	var regen := "Bonus +%d" % (int(e.value) - top) if int(e.value) > top else ("Full" if next == null else "+1 in " + P0Logic.duration(float(next)))
	_energy.show_energy(int(e.value), top, regen, 0)

func energy_now() -> int:
	var probe := farm.duplicate(true)
	return int(ParcelFarm.settle_energy(rules, probe, server_now()).value)

func _room_frame(view: Dictionary, dt: float) -> void:
	super._room_frame(view, dt)
	if _markers_root != null and _markers_root.visible: _markers_frame()

## The world prompts as the Travel Post draws them: an icon button over each facility's badge point, the one in reach
## opened into its name strip (LOCK-07 v2), the stove's READY on its button and strip (LOCK-11).
func _markers_frame() -> void:
	var marks := {}
	if not kitchen.is_open():
		for n in _tappable():
			var m := _marker(n, {})
			if not m.is_empty(): marks[n] = m
	var open := card_pick(marks) if not marks.is_empty() else ""
	var area := Rect2(Vector2.ZERO, _view())
	for n in marks:
		var m: Dictionary = marks[n]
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
		icon.status = int(m.get("status", -1))
		icon.place_at(at)
		var on := area.has_point(at)
		if n == open and on:
			bar.icon = m.icon
			bar.text = str(m.name)
			bar.fact = str(m.get("fact", ""))
			bar.status = int(m.get("status", -1))
			bar.side = strip_side(bar, at, area)
			bar.anchor_at(at)
			if not bar.visible:
				bar.set_openness(0.0)
				bar.visible = true
				bar.expand()
			icon.visible = false
		else:
			bar.visible = false
			icon.visible = on
	for n in _icons:
		if not marks.has(n):
			(_icons[n] as Control).visible = false
			(_bars[n] as Control).visible = false

## Which way an open strip runs: to the right as before, flipped at the screen's edge as P0's strips (P0Ui._name_bar_side
## ①, 不知火舞 on #59: the whole strip on screen with SPACE_ROW to spare; if neither side fits, the roomier one). SEN-C-271:
## the opening shot that takes in the cabinet puts the door's button near the right edge, where `Farm` ran off it.
static func strip_side(bar: UiWorldNameBar, at: Vector2, area: Rect2) -> int:
	var spare := func(d: int) -> float:
		var r := bar.rect_for(at, d)
		return minf(r.position.x - area.position.x, area.end.x - r.end.x) - UiTokens.SPACE_ROW
	var right: float = spare.call(UiWorldNameBar.Dir.RIGHT)
	if right >= 0.0: return UiWorldNameBar.Dir.RIGHT
	return UiWorldNameBar.Dir.LEFT if spare.call(UiWorldNameBar.Dir.LEFT) > right else UiWorldNameBar.Dir.RIGHT

func _prompt_point(n: String) -> Vector2:
	if n == CABINET: return cam.unproject_position(anchor(CABINET).global_position)
	var badge := anchor("badge_stove") if n == STOVE else anchor("badge_exit")
	return cam.unproject_position(badge.global_position if badge else anchor(n).global_position)

func prompt_at(screen: Vector2) -> String:
	for n in _bars: if (_bars[n] as Control).visible and (_bars[n] as UiWorldNameBar).hit_rect().has_point(screen): return n
	for n in _icons: if (_icons[n] as Control).visible and (_icons[n] as UiWorldIconButton).hit_rect().has_point(screen): return n
	return ""

## A tap on the scene (the touchpad): a prompt or the stove's art walks there; a double tap recenters.
func tap_scene(screen: Vector2, double := false) -> bool:
	if _leaving or kitchen.is_open() or _bag != null or _cabinet != null: return false
	var n := prompt_at(screen)
	if n == "": n = pick(screen)
	if n != "":
		walk_to(n)
		return true
	if double: p0_recenter()
	return false

# ---------------------------------------------------------------- the bag (eating, as P0's rooms: the Bag alone)
## The bag over the room, as the farm's (C-353, ParcelFarming.open_bag): `Items · Blueprints` tabs on the band. Items: the
## parcel's items (not the blueprints) in the farm's three-column grid, a dish's line naming its quality and its Eat key
## (`Eat · +N Energy`; greyed `Energy full`). Blueprints: the blueprint book's page with nothing to place here
## (show_bag_tab). The Bag end opens Items (no blueprint can be placed indoors); `tab` opens that page.
func open_bag(focus := "", tab := TAB_ITEMS, page := "") -> void:
	if _bag != null or _cabinet != null or farm.is_empty() or kitchen.is_open(): return
	_bag = UiModalPanel.new("Bag", BAG_HERO)
	_bag.name = "BagPanel"
	_bag.close_requested.connect(close_bag)
	# SEN-C-665: as the farm's, the panel stays under the top bar (its Energy) when the Eat key makes it taller.
	if _top != null: _bag.clear_top = _top.offset_top + _top.get_combined_minimum_size().y
	_tabs = UiPanelTabs.new(TAB_TITLES)
	_tabs.tab_selected.connect(func(i: int): show_bag_tab(TAB_ITEMS if i == 0 else TAB_BLUEPRINTS))
	_bag.set_tabs(_tabs)
	# SEN-C-641: the farm's second row on top of the Items page, outside the scrolling slots; All unless asked (a seed: Seeds).
	if _bag_cats.is_empty(): _bag_cats = BagPages.categories(rules)
	# SEN-C-816: animals new in the bag open it on Animals, as the farm's.
	var seen := AnimalsPage.seen_counts(farm.get("bag", {}), farm.get("bag_animals", {}))
	var animals_new := not AnimalsPage.fresh_kinds(BagSeen.peek_fresh(bag_seen_path, parcel_id, seen)).is_empty()
	bag_page = page if BagPages.PAGES.has(page) else BagPages.page_for(_bag_cats, focus, animals_new)
	_sub_tabs = UiSubTabs.new(BagPages.PAGES)
	_sub_tabs.selected = BagPages.PAGES.find(bag_page)
	_sub_tabs.bleed = UiModalPanel.SCROLL_BLEED   # SEN-C-816 (V-2958): a scrolling row shows to the panel's edges
	_sub_tabs.tab_selected.connect(func(i: int): show_bag_page(BagPages.PAGES[i]))
	_bag.body.add_child(_sub_tabs)
	var grid := GridContainer.new()
	grid.name = "BagSlots"
	grid.columns = BAG_COLUMNS
	grid.add_theme_constant_override(&"h_separation", int(UiTokens.SIZE_PANEL_SLOT_GAP))
	grid.add_theme_constant_override(&"v_separation", int(UiTokens.SIZE_PANEL_ROW_GAP))
	_bag.scrolling(grid)   # C-280: on a short screen the slots scroll; Bag, ✕ and the Eat key stay on it
	_bag_line = UiKit.label("", UiTokens.STYLE_TYPE_CAPTION, UiTokens.COLOR_TEXT_SECONDARY)
	_bag_line.name = "PickedName"
	_bag_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bag.body.add_child(_bag_line)
	_eat = UiCommandButton.new("Eat", UiCommandButton.Kind.PRIMARY, true)
	_eat.name = "Eat"
	_eat.sends = true
	_eat.visible = false
	_eat.activated.connect(_on_eat)
	_bag.body.add_child(_eat)
	_ui.add_child(_bag)
	_ui.move_child(_toast, -1)
	_bag_picked = ""
	bag_fresh = BagSeen.take_fresh(bag_seen_path, parcel_id, seen)   # C-358: as the farm's open_bag
	_draw_bag()
	show_bag_tab(tab)
	if focus != "" and bag_tab == TAB_ITEMS: pick_bag_item(focus)
	_bag.open()
	_bag.stagger(((_bag.scroll_part().get_node("BagSlots").get_children() if animals_page == null else [animals_page])
		if bag_tab == TAB_ITEMS else blueprint_page.get("cards")))   # M-06
	_bar.visible = false

## C-353: shows the bag's page `tab` (TAB_ITEMS / TAB_BLUEPRINTS), as the farm's bag does. Items keeps its slots, name
## line and Eat key; Blueprints gets a fresh blueprint page (its cards as the bag holds them now).
func show_bag_tab(tab: String) -> void:
	if _bag == null: return
	bag_tab = TAB_BLUEPRINTS if tab == TAB_BLUEPRINTS else TAB_ITEMS
	var items := bag_tab == TAB_ITEMS
	_tabs.selected = 0 if items else 1
	# the second-row tabs (SEN-C-641), the slots' scroll box and the name line
	for part: Control in [_sub_tabs, _bag.scroll_box(), _bag_line]: part.visible = items
	if not items: pick_bag_item("")
	_show_animals(items and bag_page == BagPages.ANIMALS)
	if blueprint_page != null:
		blueprint_page.queue_free()
		blueprint_page = null
	if not items:
		blueprint_page = make_blueprint_page()
		_bag.body.add_child(blueprint_page)

## SEN-C-641 (C-640 §2.1, as the farm's ParcelFarming.show_bag_page): the Items page's `page` in this opening; only the
## slots change (All's rows), back at their top, fading in; the item picked stays picked while the page shows it.
func show_bag_page(page: String) -> void:
	if _bag == null or not BagPages.PAGES.has(page): return
	bag_page = page
	if _sub_tabs != null: _sub_tabs.selected = BagPages.PAGES.find(page)
	# SEN-C-816: Animals in the slots' place, as the farm's bag.
	if page == BagPages.ANIMALS:
		pick_bag_item("")
		_show_animals(true)
		_bag.stagger_items([animals_page])
		return
	_show_animals(false)
	_draw_bag()
	_bag.scroll_to_top()
	if _bag_picked != "": _bag.reveal(_bag_slots[_bag_picked])
	_bag.stagger_items(_bag.scroll_part().get_node("BagSlots").get_children())

# ---------------------------------------------------------------- animals in the bag (SEN-C-816)
## What the Animals page shows here: the bag's animals and the houses of the parcel the cottage stands on.
func animals_model() -> Dictionary:
	return AnimalsPage.model_of(rules, farm.get("bag_animals", {}), ParcelFarm.buildings_of(farm), true, AnimalsPage.fresh_kinds(bag_fresh))

## As the farm's bag (ParcelFarming._show_animals): the page in the slots' place, their box's height.
func _show_animals(on: bool) -> void:
	if _bag == null: return
	if not on:
		if _animals_box != null: _animals_box.queue_free()
		_animals_box = null
		animals_page = null
		_bag.scroll_box().visible = bag_tab == TAB_ITEMS
		return
	if _animals_box == null:
		var h := _bag.scroll_height()   # All's rows, or less where the panel gives way on a short screen
		animals_page = AnimalsPage.new(animals_model(), animal_picture, _thumb)
		animals_page.place_requested.connect(_place_animal)
		animals_page.stow_requested.connect(_stow_animal)
		_animals_box = AnimalsPage.holder(animals_page, h)
		_bag.body.add_child(_animals_box)
		_bag.body.move_child(_animals_box, _bag.scroll_box().get_index() + 1)
	_bag.scroll_box().visible = false
	if _eat != null: _eat.visible = false

## An animal's picture (BlueprintThumbs, as the farm's).
func animal_picture(look: String) -> Texture2D:
	if _thumbs == null:
		_thumbs = Thumbs.new()
		_thumbs.name = "BlueprintThumbs"
		add_child(_thumbs)
	return _thumbs.animal(look, 1.0)

func _place_animal(kind: String, building: int) -> void:
	await _animal_command({"type": "place_animal", "building": building}, AnimalsPage.placed_line(kind), AnimalsPage.COPY.place_failed)

func _stow_animal(building: int) -> void:
	var kind := ""
	for b: Dictionary in ParcelFarm.buildings_of(farm):
		if int(b.get("id", 0)) == building: kind = str(b.get("type", ""))
	await _animal_command({"type": "stow_animal", "building": building}, "", AnimalsPage.COPY.move_failed, kind)

## One place_animal / stow_animal, as the farm's bag sends it: the line it ends with (what came along named), or the
## failed line with the animal back; a refusal from a changed save says nothing.
func _animal_command(command: Dictionary, done: String, failed: String, stowed := "") -> void:
	var before: Dictionary = farm.get("bag", {}).duplicate()
	var result := await send(command)
	var page := animals_page
	var stale: bool = str(result.get("code", "")) in AnimalsPage.STALE_CODES
	if result.get("ok", false):
		var gains := {}
		for id: String in farm.get("bag", {}):
			if int(farm.bag[id]) > int(before.get(id, 0)): gains[id] = int(farm.bag[id]) - int(before.get(id, 0))
		toast(done if stowed == "" else AnimalsPage.moved_line(stowed, gains, item_name))
		# C-784 B5: the new-animal dots have been seen once one is placed or taken back.
		for id: String in bag_fresh.keys():
			if id.begins_with(AnimalsPage.SEEN_PREFIX): bag_fresh.erase(id)
	elif not stale:
		toast(failed)
	if page != null and is_instance_valid(page):
		if result.get("ok", false) or stale: page.refresh(animals_model())
		else: page.fail()

## C-353: the farm's blueprint book page for the save as it is now (Book.entries_for, the farm's cards and order) as the
## cottage shows it: a card that could be placed on the farm has the grey `Place outdoors` key (Book.indoors), so no
## placement starts indoors; no Arrange (the farm's mode). Its keys only shake when tapped.
func make_blueprint_page() -> Control:
	var entries := Book.indoors(Book.entries_for(rules, farm, item_name, ParcelItems.icon_of))
	return Book.new(entries, _thumb, false)

## C-358: an item's name as the farm's bag and blueprint book name it (ParcelFarming.item_name, the same table).
func item_name(id: String) -> String:
	return ParcelItems.display_name(item_names, id)

## A blueprint card's picture (BlueprintThumbs, as the farm's book), drawn the first time it is asked for in here.
func _thumb(type: String) -> Texture2D:
	if _thumbs == null:
		_thumbs = Thumbs.new()
		_thumbs.name = "BlueprintThumbs"
		add_child(_thumbs)
	return _thumbs.texture(type, Building.base_of(rules.buildings[type]), cell_m)

func close_bag() -> bool:
	if _bag == null: return false
	close_lock(true)   # SEN-C-818: nothing saved
	_bag.close()
	_bag = null
	_tabs = null
	_sub_tabs = null
	bag_page = ""
	_page_empty = false
	blueprint_page = null
	bag_tab = ""
	_bag_slots = {}
	animals_page = null
	_animals_box = null
	_bar.visible = not kitchen.is_open()
	return true

func bag_open() -> bool: return _bag != null

## SEN-C-818: the lock card for `id` over the open bag, as the farm's (ParcelFarming.open_lock): saved at once through send(),
## the answer redraws the pills, a toast says what was saved.
func open_lock(id: String) -> void:
	if _bag == null or lock_card != null or busy or not ParcelFarm.lockable(rules, id): return
	lock_card = LockCard.new(id, item_name(id), KitchenCopy.item_icon(id), int(farm.get("bag", {}).get(id, 0)), ParcelFarm.locked(farm, id),
		ParcelFarm.lock_max(rules), func(c: Dictionary) -> Dictionary: return await send(c))
	lock_card.saved.connect(func(item: String, count: int):
		if _toast == null: return
		var text: String = LockCard.COPY.locked_toast % [item_name(item), count] if count > 0 else LockCard.COPY.unlocked_toast % item_name(item)
		_toast.show_toast(text, ToastLayer.Severity.SUCCESS, "", 0.0, KitchenCopy.item_icon(item)))
	var card := lock_card
	lock_card.closed.connect(func(): if lock_card == card: lock_card = null)
	_ui.add_child(lock_card)
	if _toast != null and _toast.get_parent() == _ui: _ui.move_child(_toast, -1)

## Back: the lock card closes with nothing saved (a save out waits for its answer); `now`, whatever is out. False: none.
func close_lock(now := false) -> bool:
	if lock_card == null or not is_instance_valid(lock_card):
		lock_card = null
		return false
	if now: lock_card.close()
	else: lock_card.back()
	return true

func _draw_bag() -> void:
	var grid := _bag.scroll_part().get_node("BagSlots") as GridContainer
	# C-262: the farm's bag order (its tools, seeds and crops first, then the rest as they came in), so eating a dish moves
	# nothing: the reply's bag has its keys sorted.
	# C-353 (SEN-C-294 R2): the blueprints are on the Blueprints page, not in the slots.
	var blueprints := blueprint_items()
	var ids: Array = ParcelItems.bag_order(farm.get("bag", {})).filter(func(id: String) -> bool:
		return KitchenCopy.item_name(id) != "" and not blueprints.has(id))
	# SEN-C-641 (C-640 §2.1, §3): All's rows always; the page's items (All: the tools first) from the top.
	var count := BagPages.slot_count(ids.size(), BAG_COLUMNS, BAG_MIN_SLOTS)
	ids = BagPages.page_ids(_bag_cats, ids, bag_page if not bag_page.is_empty() else BagPages.ALL)
	_page_empty = ids.is_empty()
	for c in grid.get_children():
		grid.remove_child(c)   # gone at once: a page's M-06 fades only the new slots
		c.queue_free()
	_bag_slots = {}
	for i in count:
		var slot := UiBagSlot.new()
		if i < ids.size():
			var id: String = ids[i]
			slot.name = "Slot_" + id
			slot.item = {"id": id, "icon": KitchenCopy.item_icon(id), "qty": int(farm.bag[id])}
			slot.is_new = bag_fresh.has(id)
			slot.tapped.connect(func(x: String): pick_bag_item("" if x == _bag_picked else x))
			# SEN-C-818: as the farm's bag, the lock pill and a long press on what Jasmine buys.
			slot.locked = ParcelFarm.locked(farm, id)
			slot.holdable = ParcelFarm.lockable(rules, id)
			slot.held.connect(open_lock)
			_bag_slots[id] = slot
		grid.add_child(slot)
	if not _bag_slots.has(_bag_picked): _bag_picked = ""
	pick_bag_item(_bag_picked)
	if bag_tab == TAB_BLUEPRINTS: show_bag_tab(TAB_BLUEPRINTS)   # its cards follow the save

## The rules' building blueprints (item id -> true), as ParcelFarming.blueprint_items.
func blueprint_items() -> Dictionary:
	var out := {}
	for rule in rules.get("buildings", {}).values():
		if rule is Dictionary and rule.get("blueprint") is String: out[rule.blueprint] = true
	return out

## Selects `id` in the bag: its name (a dish with its quality) and, for a dish, the Eat key.
func pick_bag_item(id: String) -> void:
	_bag_picked = id if _bag_slots.has(id) else ""
	for x: String in _bag_slots: (_bag_slots[x] as UiBagSlot).state = UiBagSlot.State.SELECTED if x == _bag_picked else UiBagSlot.State.FILLED
	if _bag_picked != "" and _bag != null: _bag.reveal(_bag_slots[_bag_picked])   # C-280: in view as the Eat key shows
	if _bag_line == null: return
	var name := KitchenCopy.item_name(_bag_picked)
	var line := Meals.dish_line(_bag_picked, name)
	_bag_line.text = "" if _bag_picked == "" else "%s ×%d" % [line if line != "" else name, int(farm.bag.get(_bag_picked, 0))]
	# SEN-C-818 (T11): `Egg ×12 · 5 locked`, as the farm's bag.
	if _bag_picked != "" and ParcelFarm.locked(farm, _bag_picked) > 0:
		_bag_line.text = LockCard.COPY.name_locked % [_bag_line.text, ParcelFarm.locked(farm, _bag_picked)]
	# SEN-C-641 (C-640 §5): an empty category page says so (`No fish`); an empty All says nothing.
	if _bag_picked == "" and _page_empty: _bag_line.text = str(BagPages.EMPTY.get(bag_page, ""))
	var eat := _eat_state(_bag_picked)
	_eat.visible = not eat.is_empty() and bag_tab != TAB_BLUEPRINTS
	if not eat.is_empty():
		_eat.label = str(eat.text)
		_eat.reason = str(eat.reason)

## What the bag's Eat key does for `id`: a dish's Eat (C-224), the Coffee's Drink (SEN-C-629, as the farm's bag), else {}.
func _eat_state(id: String) -> Dictionary:
	if id == "": return {}
	var drink := Coffee.drink_state(rules, farm, id, server_now())
	return drink if not drink.is_empty() else Meals.eat_state(rules, farm, id, server_now())

func _on_eat() -> void:
	var eat := _eat_state(_bag_picked)
	if eat.is_empty() or str(eat.reason) != "" or busy: return
	var drinking := str(eat.command.type) == "drink_coffee"
	var before := energy_now()
	var result := await send(eat.command)
	if result.get("ok", false):
		var gain := energy_now() - before
		toast("+%d Energy" % gain if gain > 0 else "Eaten")
	elif str(result.get("code", "")) == "ENERGY_FULL": toast(Coffee.FULL)
	elif drinking:
		if str(result.get("code", "")) != "NO_COFFEE": toast(Coffee.DRINK_FAILED)   # gone meanwhile: the bag redraws
	else: toast("That didn't work.")

# ---------------------------------------------------------------- the warming cabinet (SEN-C-225)
## The cabinet's sheet over the room (P0's COOK-P0-6): its dishes, Eat and Take one; the bottom controls step aside.
func open_cabinet() -> void:
	if _cabinet != null or _bag != null or farm.is_empty() or kitchen.is_open() or not has_cabinet(): return
	_cabinet = CabinetSheet.new(rules, farm, server_now)
	_cabinet.safe_bottom = _safe_bottom()
	_cabinet.close_requested.connect(close_cabinet)
	_cabinet.command.connect(_on_cabinet_command)
	_ui.add_child(_cabinet)
	_ui.move_child(_toast, -1)
	_bar.visible = false
	set_room_controls(false)
	focus(CABINET, cabinet_shot())

## SEN-C-271 ②: the shot while the cabinet's sheet is open — pushed in on the cabinet (as the stove's, focus()), centred
## in the band from the HUD's bottom to the sheet's × (44, CLOSE_GAP over its top); closing it eases back to following.
const CABINET_SHOT := 0.6   # of the room's view: the cabinet with the player in front of it
func cabinet_shot() -> Dictionary:
	var view := _view()
	var sheet_top := 1.0 - (CabinetSheet.HEIGHT + CabinetSheet.CLOSE_GAP + 44.0 + _safe_bottom()) / maxf(view.y, 1.0)
	return {band = band_below_hud(sheet_top), size = view_size() * CABINET_SHOT, release_on_move = false}

func close_cabinet() -> bool:
	if _cabinet == null: return false
	_cabinet.queue_free()
	_cabinet = null
	release_focus()
	set_room_controls(not kitchen.is_open())
	return true

func cabinet_open() -> bool: return _cabinet != null

## Eat from the cabinet (`+N Energy`) or take one into the bag (`Bag · Carrot Cake ×2`); a refusal says why.
func _on_cabinet_command(command: Dictionary) -> void:
	if busy: return
	var before := energy_now()
	var result := await send(command)
	if not result.get("ok", false):
		toast("Energy full" if str(result.get("code", "")) == "ENERGY_FULL" else "That didn't work.")
		return
	if str(command.type) == "cabinet_take":
		var item := str(command.item)
		toast(KitchenCopy.IN_BAG % [KitchenCopy.item_name(item), int(farm.get("bag", {}).get(item, 0))])
	else:
		var gain := energy_now() - before
		toast("+%d Energy" % gain if gain > 0 else "Eaten")

# ---------------------------------------------------------------- leaving
func leave() -> void:
	if _leaving: return
	if kitchen != null and kitchen.is_open(): kitchen.close()
	super.leave()
	if not _pending_pop:
		_pending_pop = true
		_pop.call_deferred()

## After the commands on their way (a round's inputs sent as the kitchen closed): the farm reads the save once they landed.
func _pop() -> void:
	while busy and is_inside_tree(): await get_tree().process_frame
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.top_instance() == self: router.pop_instance()

## Android Back: the kitchen first (a minigame asks `Stop cooking?`, LOCK-20 增补), then the bag; otherwise the player
## walks out through the door (P0Room).
func is_back_navigation_locked() -> bool:
	if _voice_row != null and bool(_voice_row.call("back")): return true   # SEN-C-542: its Friends page or card first
	if phone_key != null and phone_key.close_phone(): return true   # SEN-C-598: the phone first, as on the farm
	if kitchen != null and kitchen.back(): return true
	if close_lock(): return true   # SEN-C-818
	if close_bag(): return true
	if close_cabinet(): return true
	return super.is_back_navigation_locked()

func suspend() -> void:
	super.suspend()
	if _hud: _hud.hide()

func resume() -> void:
	super.resume()
	if _hud: _hud.show()
