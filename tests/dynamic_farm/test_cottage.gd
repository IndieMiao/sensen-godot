extends SceneTree
## C-224: the cottage's interior and kitchen (parcel_cottage.tscn), headless on the local stand-in for the parcel save.
## The room runs without the P0 runtime on SEN-C-226's art and rig; the stove (one button, `Stove · 1/1 free`) and the
## door (`Farm`) take taps; a tap on the stove walks there and opens the kitchen: the camera pushes in, the drawer has
## Cookbook and Experiment and one `Cook` key; each of the three minigames plays one dish through the save (QA autoplay at
## a sharp hand): cooking takes the ingredients, the round's inputs reach the save, the pot waits, collecting puts the
## server-judged dish in the bag and the reveal shows its quality; Back mid-round asks `Stop cooking?`; the bag eats a dish
## for Energy; the door pops the room.
## SEN-C-271: on a 1080×2400 phone (360×800) the opening shot takes in the warming cabinet's button and the door's with the
## player; opening the cabinet's sheet pushes the camera in on the cabinet, above the sheet; closing it lets go.
## C-262: after collecting, Cookbook is back on the dish last cooked (also a row below the fold, scrolled into view); the
## bag keeps its order when a dish is eaten (the save's reply has its keys sorted); Experiment's grid is centred.
## C-280: on a 1600×2560 tablet (400×640) a bag of five rows with a dish picked keeps Bag, ✕ and the Eat key on the
## screen (the slots scroll inside the panel, the dish in view); on the phone it stays at C-L4's centre, as before
## (SEN-C-665: or under the top bar when the centre would cover it).
## C-353 (SEN-C-294 R2 as C-302's farm bag): the bag has the farm's hero and `Items · Blueprints` tabs; Items holds no
## blueprints; Blueprints is the farm's blueprint book page where nothing is placed (a card that could be placed says
## `Place outdoors`, greyed; no Arrange); the Bag end opens Items; the quick bar stays the Bag end alone (LOCK-07).
## C-358: the Blueprints page names materials by the farm's name table passed in at the door (as the farm's book); the
## Items slots carry the farm's new-item dot by its record (an item whose count grew since a bag was last opened, on the
## farm or here), gone on the next opening; every count lies inside its slot, a two-digit one off the panel's edge.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_cottage.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const SCENE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
const T0 := 1795392000000
const PARCEL := "p-3512001"
## The save's folder, one per process: every checkout of the project on a machine shares one user:// (app_userdata/
## SensenAvatar), so a fixed folder let a second run (another worktree or session) empty or overwrite this run's save
## mid-round (C-670/C-671: the pot gone, its round never reaching the wait). Removed again when the run ends.
var save_dir := "user://test_parcel_cottage_%d" % OS.get_process_id()
var checks := 0
var failures := 0
var clock := [T0]

class Router extends Node:
	var stack: Array = []
	var pops := 0
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		pops += 1
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _wait_for(cond: Callable, secs := 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

## Every Label / Button text as drawn (after automatic translation) under `node`.
func _shown(node: Node) -> Array:
	var out := []
	for n in [node] + node.find_children("*", "", true, false):
		if not (n is Control) or not (n as Control).is_visible_in_tree(): continue
		if (n is Label or n is Button) and str(n.text) != "": out.append(String(n.atr(n.text)))
	return out

func _cjk(texts: Array) -> Array:
	var re := RegEx.create_from_string("[\\x{3000}-\\x{9fff}\\x{ff00}-\\x{ffef}]")
	return texts.filter(func(t): return re.search(str(t)) != null)

func _run() -> void:
	# A Chinese locale with the kitchen's words: the cottage stays English (LOCK-23, as the farm: auto-translation off).
	var zh := Translation.new()
	zh.locale = "zh_CN"
	for pair in [["Cook", "烹饪"], ["Cookbook", "菜谱"], ["Experiment", "实验"], ["Cottage", "小屋"], ["Stove", "灶台"], ["Farm", "农场"],
			["Eat", "吃"], ["Bag", "背包"], ["Done!", "完成"], ["Stop cooking?", "停止烹饪？"], ["Items", "物品"], ["Blueprints", "蓝图"],
			["Place outdoors", "到室外摆放"]]:
		zh.add_message(pair[0], pair[1])
	TranslationServer.add_translation(zh)
	TranslationServer.set_locale("zh_CN")
	DirAccess.make_dir_recursive_absolute(save_dir)
	_clear_save_dir()
	var router := Router.new()
	RouterFixture.install(root, router)
	var store := LocalStore.new(PARCEL, save_dir)
	# The save's clock runs with real time (a round's inputs are taken up to how long the pot has cooked), plus jumps.
	var started := Time.get_ticks_msec()
	store.now_ms = func() -> int: return clock[0] + Time.get_ticks_msec() - started
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = T0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.bag = {"crop_carrot": 4, "wild_herb": 3, "crop_cabbage": 1, "crop_potato": 1}
	farm.energy = {"value": 120, "at": T0, "rested_on": null}
	farm.level = 3   # SEN-C-754 (R6): Cooking opens at farm Lv3
	farm.coins = 75
	store._save(farm, 5)
	ParcelCoins.forget()
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": farm, "farm_version": 5, "clock_offset": T0 - int(Time.get_unix_time_from_system() * 1000.0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	_check(not room.use_runtime and room.rt == null, "the room runs without the P0 runtime")
	_check(room.art.scene_file_path.ends_with("cottage_kitchen/cottage_kitchen.tscn") and room.get_node_or_null("CottageView") != null,
		"SEN-C-226's kitchen and its own rig")
	_check(room.anchor("spawn") != null and room.anchor("exit") != null and room.anchor("stand_stove") != null and room.anchor("cam_stove_1") != null
		and room.anchor("pot_1") != null and room.anchor("pot_2") == null, "anchors from the art: one burner before the extension")
	var taps := Array(room._tappable())
	taps.sort()
	_check(taps == ["exit", "use_stove"], "only the stove (one button) and the door take taps (%s)" % [taps])
	var stove_mark: Dictionary = room._marker("use_stove", {})
	_check(stove_mark.name == "Stove" and stove_mark.fact == "1/1 free", "the stove's strip: Stove · 1/1 free (SEN-Q-343)")
	_check(room._marker("exit", {}).name == "Farm", "the door leads to the Farm")
	var hud: Node = room.get_node("RoomHud")
	_check(hud.find_child("Energy", true, false) is UiEnergyChip and hud.find_child("QuickBar", true, false) != null, "Energy chip and the Bag")
	# SEN-C-623 (design SEN-C-622 图 5, owner SEN-Q-971): the farm's coins capsule under the top bar at the right.
	var top: Control = room._top
	var coin_rect: Rect2 = room.coins.get_global_rect()
	var screen_w: float = room.get_viewport().get_visible_rect().size.x
	_check(room.coins.visible and room.coins.label.text == "75" and room.coins.get_parent() != top
		and is_equal_approx(coin_rect.end.x, screen_w - 8.0) and is_equal_approx(coin_rect.position.y, top.get_global_rect().end.y + 4.0),
		"the save's 75 coins under the top bar at the right (%s, bar %s)" % [coin_rect, top.get_global_rect()])
	_check(is_equal_approx(coin_rect.size.x, room.coins.get_combined_minimum_size().x) and coin_rect.position.x > screen_w * 0.5,
		"… as small as its contents, not stretched across the row: %s (screen %s)" % [coin_rect, screen_w])
	var bar_keys: Array = top.get_children().filter(func(c): return not str(c.name).begins_with("@")).map(func(c): return str(c.name))
	_check(bar_keys == ["Back", "Place", "Energy"], "the bar keeps its keys and order (%s)" % [bar_keys])
	# SEN-C-623 × SEN-C-598: the coins capsule (under the bar at the right) and the phone button (bottom right) both show, apart.
	_check(room.phone_key != null and room.phone_key.button.is_visible_in_tree() and room.coins.is_visible_in_tree()
		and not room.phone_key.button.get_global_rect().intersects(coin_rect), "the coins and the phone button both show, apart (coins %s, phone %s)"
		% [coin_rect, room.phone_key.button.get_global_rect() if room.phone_key != null else Rect2()])
	# SEN-C-661: the phone key's tip (a task row's line) is a pill under the coins capsule, not over it on the second row.
	if room.phone_key != null:
		var tip: ToastLayer = room.phone_key.tip_layer()
		tip.show_toast("Head back to the map and tap Washington Square for a coop blueprint.", ToastLayer.Severity.INFO)
		var tip_pill: Control = tip._panel
		var under := func() -> bool: return tip_pill.is_visible_in_tree() and is_equal_approx(tip_pill.get_global_rect().position.y, coin_rect.end.y + ToastLayer.PILL_GAP)
		_check(await _wait_for(under) and not tip_pill.get_global_rect().intersects(coin_rect) and not tip_pill.get_global_rect().intersects(top.get_global_rect()),
			"SEN-C-661: the phone tip's pill %s under the coins capsule %s and the bar" % [tip_pill.get_global_rect(), coin_rect])
		tip.dismiss()
	_check(room.cam.projection == Camera3D.PROJECTION_ORTHOGONAL and absf(rad_to_deg(asin(room._cam_dir.y)) - 33.0) < 0.5
		and absf(rad_to_deg(atan2(room._cam_dir.x, room._cam_dir.z)) - 45.0) < 0.5, "the 45° / 33° view (LOCK-34)")
	# A tap on the stove: the player walks to it and the kitchen opens, pushed in. C-666: the tap goes through the room's
	# touchpad (the outpost's), which must reach tap_scene although the cottage has no emote ring (no emote_tap).
	var at: Vector2 = room.cam.unproject_position(room.anchor("use_stove").global_position)
	var pad: Control = hud.find_child("TouchPad", true, false)
	_check(pad != null and not room.has_method("emote_tap"), "the cottage's touchpad, a room without the emote ring")
	_pad_tap(pad, pad.get_global_transform().affine_inverse() * at)
	_check(room.actor.mover.is_moving() or room.kitchen.is_open(), "a touchpad tap on the stove's button walks there")
	_check(await _wait_for(func(): return room.kitchen.is_open()), "walking up to the stove opens the kitchen")
	var k: Node = room.kitchen
	_check(room.is_focused() and not room.actor.visible, "the camera pushes in, the player steps out of the shot")
	_check(is_instance_valid(k.drawer) and k.drawer.find_child("Tabs", true, false).tabs().size() == 2 and k.drawer.cook_button.label == "Cook",
		"the drawer: two tabs, one Cook key (LOCK-20)")
	_check(k.get("_stove_chip") == null, "one burner: no ‹ › and no Stove chip")
	_check(room.coins.is_visible_in_tree() and room.coins.label.text == "75", "at the stove (the kitchen) the coins stay (SEN-C-623, design 图 6)")
	_check(room.coins.get_global_rect().is_equal_approx(coin_rect), "… where they were, as small (%s)" % room.coins.get_global_rect())
	await _cookbook_drag(k.drawer)
	var chinese := _cjk(_shown(room.get_node("RoomHud")))
	_check(chinese.is_empty() and _shown(room.get_node("RoomHud")).has("Cook"), "the kitchen stays English under a Chinese locale %s" % [chinese])
	# Each minigame, one dish, played sharp by the QA autoplay.
	k.autoplay = 0.0
	for c in [["carrot_cake", "chop"], ["herbal_tea", "heat"], ["cabbage_potato_stew", "order"]]:
		await _cook(room, k, store, str(c[0]), str(c[1]))
	# C-262: the stew used the only cabbage and potato; Cookbook stays on it and the key says what is missing.
	_check(k.drawer.recipe == "cabbage_potato_stew" and k.drawer.cook_reason().begins_with("Need "),
		"the dish last cooked stays picked when the bag cannot cook it again: %s (%s)" % [k.drawer.recipe, k.drawer.cook_reason()])
	# … and the same dish again needs no new pick: closing and opening the kitchen keeps it too.
	k.close()
	k.open()
	_check(await _wait_for(func(): return k.phase == k.Phase.COMPOSE and is_instance_valid(k.drawer), 5.0)
		and k.drawer.tab == 0 and k.drawer.recipe == "cabbage_potato_stew", "the kitchen opens again on the dish last cooked")
	# Back mid-round asks Stop cooking?; Stop reports what was played and the pot cooks on.
	k.autoplay = -1.0
	k.drawer.select("carrot_cake")
	k.drawer.cook_button.activated.emit()
	_check(await _wait_for(func(): return k.phase == k.Phase.PLAY), "a fourth round starts")
	_check(room.is_back_navigation_locked() and is_instance_valid(k._stop), "Back in a round asks Stop cooking?")
	(k._stop.find_child("Stop", true, false) as UiCommandButton).activated.emit()
	_check(await _wait_for(func(): return k.phase == k.Phase.WAIT, 5.0), "Stop: the round ends and the pot waits")
	await _wait_for(func(): return not room.busy)
	_check(Kitchen.pot_on(room.farm, 1).get("inputs") is Array, "the inputs so far were reported")
	k.close()
	_check(not k.is_open() and room.actor.visible and await _wait_for(func(): return not room.is_focused(), 3.0),
		"the kitchen closes, the camera eases back, the player is back")
	# The bag: the farm's grid, inside the panel (W-849: five columns ran off the right edge).
	# C-262: the bag as a collect's reply has it, the new dish after the save's sorted keys: here the keys reversed, so
	# the order first shown is not the sorted one the next reply brings.
	var shuffled: Dictionary = room.farm.duplicate(true)
	shuffled.bag = {}
	var keys: Array = room.farm.bag.keys()
	keys.reverse()
	for id: String in keys: shuffled.bag[id] = room.farm.bag[id]
	room.adopt({"farm": shuffled, "farm_version": room.farm_version})
	room.open_bag()
	var farm_scene: GDScript = load("res://scenes/dynamic_farm/parcel_farming.gd")  # at run time: P0's scripts need the autoloads
	var grid: GridContainer = room._bag.scroll_part().get_node("BagSlots")
	_check(grid.columns == farm_scene.BAG_COLUMNS and grid.get_child_count() >= farm_scene.BAG_MIN_SLOTS, "the bag has the farm's %d columns" % grid.columns)
	var room_for := UiTokens.SIZE_PANEL_W - 2.0 * UiTokens.SIZE_PANEL_PAD
	_check(grid.get_combined_minimum_size().x <= room_for, "the bag's grid fits the panel (%.0f ≤ %.0f)" % [grid.get_combined_minimum_size().x, room_for])
	# A dish and its Eat key, eating gives Energy.
	var dish := ""
	for id: String in room.farm.bag: if id.begins_with("dish_"): dish = id
	# C-262: eat the dish the bag shows in the middle of the others (the save's keys come back sorted after each reply).
	var order := _slot_ids(grid)
	var dishes := order.filter(func(id: String) -> bool: return id.begins_with("dish_"))
	_check(dishes.size() >= 3, "the bag shows the three dishes (%s)" % [order])
	if dishes.size() >= 3: dish = dishes[1]
	_check(int(room.farm.bag.get(dish, 0)) == 1, "one %s to eat" % dish)
	room.pick_bag_item(dish)
	var eat: UiCommandButton = room._eat
	_check(eat.visible and eat.label.begins_with("Eat · +") and eat.reason == "", "a dish in the bag: Eat · +N Energy (%s)" % eat.label)
	var before: int = room.energy_now()
	room._on_eat()
	_check(await _wait_for(func(): return room.energy_now() > before), "eating gives Energy (%d → %d)" % [before, room.energy_now()])
	await _wait_for(func(): return not room.busy)
	await process_frame
	var kept := order.filter(func(id: String) -> bool: return id != dish)
	_check(_slot_ids(grid) == kept, "eating keeps the bag's order: %s → %s" % [order, _slot_ids(grid)])
	var saved := Array(room.farm.bag.keys()).filter(func(id: String) -> bool: return kept.has(id))
	_check(saved != kept, "… although the reply's keys came back in another order (%s)" % [saved])
	room.close_bag()
	room.open_bag()
	_check(_slot_ids(room._bag.scroll_part().get_node("BagSlots")) == kept, "the bag opens again in that order")
	room.close_bag()
	room.leave()
	_check(await _wait_for(func(): return router.pops == 1, 5.0), "the door pops the room")
	await _upgraded(router, store)
	await _cabinet_camera(router, store)
	await _bag_fits(router, store)
	await _bag_tabs(router, store)
	await _reveal_tap()
	await _experiment_drag()
	await _recipe_below_fold()
	_bag_order()
	_reveal_tiers()
	_tray_icons()
	_dish_and_mark_art()
	print("COTTAGE_TESTS checks=%d failures=%d" % [checks, failures])
	_clear_save_dir()
	DirAccess.remove_absolute(save_dir)
	quit(1 if failures else 0)


func _clear_save_dir() -> void:
	for f in DirAccess.get_files_at(save_dir): DirAccess.remove_absolute(save_dir.path_join(f))


## SEN-C-225: a cottage with all three kitchen upgrades. The range stands for the hearth (two burners, `Stove · 2/2 free`),
## the spice rack with its four jars, the warming cabinet as a facility (`Warming Cabinet` · `2/6`) showing two plates;
## a tap walks there and opens its sheet (`Warming Cabinet 2/6`): Eat from it gives Energy, Take one moves a dish into
## the bag (`Bag · … ×1`), an empty cabinet says `No dishes yet`; Back closes it. A collected dish goes into the cabinet
## while it has room and the line says `Cabinet · … ×n`.
func _upgraded(router: Node, store: RefCounted) -> void:
	var farm: Dictionary = store.read().farm
	farm.level = 5
	farm.kitchen.upgrades = {"spice_rack": T0, "warming_cabinet": T0, "extension": T0}
	farm.kitchen.cabinet = {"dish_carrot_cake@good": 1, "dish_herbal_tea": 1}
	farm.kitchen.meals = {"day": null, "energy": 0, "eaten": {}}
	farm.energy = {"value": 120, "at": int(store.now_ms.call()), "rested_on": null}
	store._save(farm, int(store.read().farm_version))
	var read: Dictionary = store.read()
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": read.farm, "farm_version": int(read.farm_version),
		"clock_offset": int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	var stove: Node = room.art.get_node("Stove")
	var free := 2 - (Kitchen.kitchen(room.farm).pots as Array).size()
	_check(stove.get_node_or_null("range") != null and room.anchor("pot_2") != null and room._marker("use_stove", {}).fact == "%d/2 free" % free,
		"the kitchen wing: the range for the hearth, two burners, Stove · %d/2 free (the pot left on stove 1 above)" % free)
	var jars: Node = room.art.get_node_or_null("SpiceRack/Stock")
	_check(jars != null and range(1, 5).all(func(i): return (jars.get_node("jar_%d" % i) as Node3D).visible), "the spice rack stands with its four jars")
	var taps := Array(room._tappable())
	taps.sort()
	_check(taps == ["exit", "use_stove", "use_warming_cabinet"], "the warming cabinet takes taps too, the rack does not (%s)" % [taps])
	var mark: Dictionary = room._marker("use_warming_cabinet", {})
	_check(mark.name == "Warming Cabinet" and mark.fact == "2/6", "the cabinet's strip: Warming Cabinet · 2/6")
	var plates := func() -> Array: return range(1, 7).map(func(i): return (room.art.get_node("WarmingCabinet/Stock/dish_%d" % i) as Node3D).visible)
	_check(plates.call() == [true, true, false, false, false, false], "two dishes, two plates (%s)" % [plates.call()])
	var at: Vector2 = room.cam.unproject_position(room.anchor("use_warming_cabinet").global_position)
	_check(room.tap_scene(at), "a tap on the cabinet's button is taken")
	_check(await _wait_for(func(): return room.cabinet_open()), "walking up to the cabinet opens its sheet")
	var sheet: Control = room._cabinet
	for i in 3: await process_frame
	_check(sheet.find_child("Header", true, false) != null and _shown(sheet).has("Warming Cabinet 2/6"), "the sheet: Warming Cabinet 2/6 (%s)" % [_shown(sheet)])
	_check(sheet.selected == "dish_carrot_cake@good" and sheet.eat_key.label == "Eat · +25 Energy" and sheet.take_key.label == "Take one",
		"the first dish selected: Eat · +25 Energy and Take one (%s)" % sheet.eat_key.label)
	var before: int = room.energy_now()
	sheet.eat_key.activated.emit()
	_check(await _wait_for(func(): return room.energy_now() == before + 25), "eating from the cabinet gives 25 Energy (%d → %d)" % [before, room.energy_now()])
	_check(Kitchen.cabinet_count(room.farm) == 1 and plates.call() == [true, false, false, false, false, false], "one dish and one plate left")
	await _wait_for(func(): return not room.busy)
	for i in 2: await process_frame
	sheet = room._cabinet
	_check(sheet.selected == "dish_herbal_tea", "the herbal tea is selected now")
	sheet.take_key.activated.emit()
	_check(await _wait_for(func(): return int(room.farm.bag.get("dish_herbal_tea", 0)) == 1), "Take one moves it into the bag")
	_check(room._toast.current_text() == "Bag · Herbal Tea ×1", "the line says where it went (%s)" % room._toast.current_text())
	for i in 2: await process_frame
	_check(sheet.find_child("Empty", true, false) != null and _shown(sheet).has("No dishes yet") and plates.call().count(true) == 0,
		"an empty cabinet: No dishes yet, no plates")
	_check(room.is_back_navigation_locked() and not room.cabinet_open(), "Back closes the cabinet's sheet")
	# Collecting with room in the cabinet: the dish goes there, the line names it.
	var KitchenUi: GDScript = load("res://scenes/dynamic_farm/cottage_kitchen_ui.gd")
	var after := {"bag": {"dish_herbal_tea": 1}, "kitchen": {"cabinet": {"dish_corn_cake@perfect": 2}}}
	var got: Dictionary = KitchenUi.collected(after, {"dish_herbal_tea": 1}, {"dish_corn_cake@perfect": 1})
	_check(got == {"id": "dish_corn_cake@perfect", "where": "cabinet"} and KitchenUi.stash_line(after, got.id, got.where) == "Cabinet · Corn Cake ×2",
		"a dish collected into the cabinet: Cabinet · Corn Cake ×2")
	# SEN-C-797 (R2): a reply reaching a Cooking level with a gift says so in here too, as PM finalised it (SEN-C-797#11).
	var table: Array = ParcelFarm.rules().skills.list.cooking.xp
	room.farm.skills = {"xp": {"cooking": float(table[15])}, "firsts": []}
	var cooked: Dictionary = room.farm.duplicate(true)
	cooked.skills = {"xp": {"cooking": float(table[16])}, "firsts": []}
	room.adopt({"farm": cooked, "farm_version": room.farm_version})
	_check(await _wait_for(func(): return room._toast.current_text() == "Cooking Lv18 · +5 Egg, +5 Milk"),
		"a Cooking level with a gift: Cooking Lv18 · +5 Egg, +5 Milk (%s)" % room._toast.current_text())
	room.leave()
	_check(await _wait_for(func(): return router.pops == 2, 5.0), "the door pops the upgraded room")

## SEN-C-271 (V-932): the cottage's camera on a 1080×2400 portrait screen (360×800 at the project's 360 width).
func _cabinet_camera(router: Node, store: RefCounted) -> void:
	var was := root.size
	root.size = Vector2i(1080, 2400)
	for i in 2: await process_frame
	var read: Dictionary = store.read()
	var farm: Dictionary = read.farm
	farm.kitchen.cabinet = {"dish_carrot_cake@good": 1}
	store._save(farm, int(read.farm_version))
	read = store.read()
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": read.farm, "farm_version": int(read.farm_version),
		"clock_offset": int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0)})
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	var view: Vector2 = room._view()
	_check(view == Vector2(360, 800), "a 1080×2400 screen is 360×800 (%s)" % view)
	var on_screen := func(n: String) -> bool:
		var p: Vector2 = room.cam.unproject_position(room.anchor(n).global_position)
		return p.x >= 14.0 and p.x <= view.x - 14.0 and p.y >= 14.0 and p.y <= view.y - 14.0
	var shown := func(n: String) -> Vector2: return room.cam.unproject_position(room.anchor(n).global_position)
	_check(on_screen.call("use_warming_cabinet") and (room._icons["use_warming_cabinet"] as Control).visible,
		"the opening shot shows the warming cabinet's button (%s)" % shown.call("use_warming_cabinet"))
	_check(on_screen.call("badge_exit"), "… and the door's button (%s)" % shown.call("badge_exit"))
	var feet: Vector2 = room.cam.unproject_position(room.actor.position)
	_check(feet.x > 0.0 and feet.x < view.x and feet.y > 0.0 and feet.y < view.y, "… with the player (%s)" % feet)
	var strip: UiWorldNameBar = room._bars.get("exit")
	_check(strip != null and strip.visible and strip.side == UiWorldNameBar.Dir.LEFT
		and strip.full_rect().position.x >= 0.0 and strip.full_rect().end.x <= view.x,
		"the door's strip near the right edge opens to the left, whole on screen (%s)" % [strip.full_rect() if strip else null])
	_check(room.strip_side(strip, Vector2(60, 400), Rect2(Vector2.ZERO, view)) == UiWorldNameBar.Dir.RIGHT,
		"… and to the right where it fits, as before")
	_check(room.tap_scene(shown.call("use_warming_cabinet")), "a tap on the cabinet's button")
	_check(await _wait_for(func(): return room.cabinet_open()), "the sheet opens at the cabinet")
	_check(await _wait_for(func(): return room._shot_k >= 0.999, 3.0) and str(room._shot.get("anchor", "")) == "use_warming_cabinet",
		"the camera pushes in on the cabinet")
	var band: Rect2 = room.cabinet_shot().band
	var at: Vector2 = shown.call("use_warming_cabinet")
	_check(absf(at.x - view.x * 0.5) < 2.0 and absf(at.y - band.get_center().y * view.y) < 2.0
		and band.end.y * view.y <= view.y - float(room.CabinetSheet.HEIGHT),
		"the cabinet centred above the sheet (%s, band %.0f–%.0f)" % [at, band.position.y * view.y, band.end.y * view.y])
	_check(room.is_back_navigation_locked() and not room.cabinet_open(), "Back closes the sheet")
	_check(await _wait_for(func(): return not room.is_focused(), 3.0), "… and the camera lets go of the cabinet")
	room.leave()
	_check(await _wait_for(func(): return router.pops == 3, 5.0), "the door pops the room")
	root.size = was
	for i in 2: await process_frame

## C-280 (SEN-C-238 V-963 ②): with five rows of items, picking a dish (its name and Eat key under the slots) made the
## centred panel taller than a 1600×2560 tablet (400×640) and pushed Bag and ✕ off its top. Now the panel stays on the
## screen: Bag, ✕ and the Eat key in view, the slots scrolling inside the panel with the dish shown, ✕ closes it. On a
## 1080×2400 phone (360×800) it fits: C-L4's centre (4 % above the middle), the slots not scrolling, as before; SEN-C-665:
## five rows centred would cover the top bar's Energy, so the panel sits CLEAR_GAP under the bar instead.
func _bag_fits(router: Node, store: RefCounted) -> void:
	var was := root.size
	var read: Dictionary = store.read()
	var farm: Dictionary = read.farm
	var kept_bag: Dictionary = farm.bag.duplicate()
	# The tablet's bag in V-963's shot: fourteen items, five rows.
	farm.bag = {}
	for id: String in ["hoe_starter", "pail", "seed_carrot", "crop_carrot", "crop_corn", "wood", "stone", "egg", "wild_herb",
			"milk", "wool", "crop_wheat", "dish_herbal_tea"]:
		farm.bag[id] = 3
	var dish := "dish_carrot_cake@good"
	farm.bag[dish] = 1
	store._save(farm, int(read.farm_version))
	for screen: Vector2i in [Vector2i(1600, 2560), Vector2i(1080, 2400)]:
		root.size = screen
		for i in 2: await process_frame
		read = store.read()
		var room: Node3D = (load(SCENE) as PackedScene).instantiate()
		room.setup({"store": store, "parcel_id": PARCEL, "farm": read.farm, "farm_version": int(read.farm_version),
			"clock_offset": int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0)})
		router.stack.append(room)
		root.add_child(room)
		for i in 6: await process_frame
		var view: Vector2 = room._view()
		var tablet := screen.x == 1600
		_check(view == (Vector2(400, 640) if tablet else Vector2(360, 800)), "%s is %s" % [screen, view])
		var on := Rect2(Vector2.ZERO, view).grow(0.5)
		room.open_bag()
		var bag: UiModalPanel = room._bag
		_check(await _wait_for(func(): return bag.frame.scale.is_equal_approx(Vector2.ONE) and bag.frame.modulate.a >= 1.0, 3.0),
			"the bag opens (%s)" % screen)
		var grid: GridContainer = bag.scroll_part().get_node("BagSlots")
		var slots: Array = _slot_ids(grid)
		_check(grid.get_child_count() == 15 and slots.has(dish), "five rows of items with the dish (%d slots)" % grid.get_child_count())
		var whole := func(c: Control) -> bool: return c.is_visible_in_tree() and on.encloses(c.get_global_rect())
		# C-353: the page tabs stand where the Bag tag was.
		var head_ok := func() -> bool: return whole.call(bag.tabs()) and whole.call(bag.close_button()) and whole.call(bag.hero_rect())
		_check(head_ok.call() and whole.call(bag.frame), "nothing picked: Bag, ✕ and the panel on the %s screen (panel %s)" % [view, bag.frame.get_global_rect()])
		if not tablet:
			# SEN-C-665: at C-L4's centre unless that puts it over the top bar (its Energy); five rows do, so it sits under it.
			var panel: Rect2 = bag.frame.get_global_rect()
			var top := maxf(view.y * 0.46 - panel.size.y * 0.5, room._top.get_global_rect().end.y + UiModalPanel.CLEAR_GAP)
			_check(absf(panel.position.y - top) < 1.0 and is_equal_approx(bag.scroll_part().size.y, grid.size.y),
				"the phone: the panel at C-L4's centre or under the top bar (top %.0f, %.0f), all its rows shown" % [panel.position.y, top])
		room.pick_bag_item(dish)
		for i in 4: await process_frame
		var eat: UiCommandButton = room._eat
		var slot: Control = room._bag_slots[dish]
		_check(eat.visible and str(room._bag_line.text).begins_with("Carrot Cake"), "the dish picked: its line and Eat key (%s)" % eat.label)
		_check(head_ok.call(), "… Bag and ✕ stay whole on the screen (tabs %s, ✕ %s)" % [bag.tabs().get_global_rect(), bag.close_button().get_global_rect()])
		_check(whole.call(eat) and whole.call(bag.frame), "… and the Eat key and the panel's foot (Eat %s, panel %s)" % [eat.get_global_rect(), bag.frame.get_global_rect()])
		_check(bag.scroll_part().get_global_rect().grow(0.5).encloses(slot.get_global_rect()), "… with the dish's slot in view (%s)" % slot.get_global_rect())
		if tablet:
			_check(bag.scroll_part().size.y < grid.size.y - 1.0, "the tablet: the slots scroll inside the panel (%.0f of %.0f)" % [bag.scroll_part().size.y, grid.size.y])
		else:
			_check(is_equal_approx(bag.scroll_part().size.y, grid.size.y), "the phone: all the rows still shown (%.0f)" % bag.scroll_part().size.y)
		room.pick_bag_item("")
		for i in 4: await process_frame
		_check(not eat.visible and head_ok.call(), "picked again: no Eat key, Bag and ✕ still there")
		bag.close_button().pressed.emit()
		_check(not room.bag_open(), "✕ closes the bag (%s)" % screen)
		var pops: int = router.pops
		room.leave()
		_check(await _wait_for(func(): return router.pops == pops + 1, 5.0), "the door pops the room")
	read = store.read()
	read.farm.bag = kept_bag
	store._save(read.farm, int(read.farm_version))
	root.size = was
	for i in 2: await process_frame

## C-353 (SEN-C-294 R2, owner SEN-Q-462, as C-302's farm bag): blueprints in the bag (a well that could be placed, a barn
## short of Timber; SEN-C-776: read as kept, with the coop's kept from the start), materials and a crop. The Bag end opens the bag on Items: the farm's hero, `Items · Blueprints` tabs
## in the tag's place, no dot; the slots without the blueprints. Blueprints: the farm's book page, the well's key greyed
## `Place outdoors`, the barn's too (C-704: a gate before its Timber gap, which its amber tile shows), no Arrange; a tap on a grey key places nothing (it only shakes).
## Items again, Back closes the bag. The quick bar is the Bag end alone, without the blueprint disc.
func _bag_tabs(router: Node, store: RefCounted) -> void:
	var read: Dictionary = store.read()
	var farm: Dictionary = read.farm
	var kept_bag: Dictionary = farm.bag.duplicate()
	farm.bag = {"blueprint_well": 1, "blueprint_barn": 1, "wood": 5, "stone": 12, "crop_carrot": 2}
	store._save(farm, int(read.farm_version))
	read = store.read()
	# C-358: the farm's name table (a name the server's content gives Timber that KitchenCopy does not know) and a seen
	# record where Stone grew (10 → 12) and the carrot came since.
	var names := {"wood": "Oak Timber"}
	var seen_path := save_dir.path_join("bag_seen.json")
	var seen_file := FileAccess.open(seen_path, FileAccess.WRITE)
	seen_file.store_string(JSON.stringify({PARCEL: {"blueprint_well": 1, "blueprint_barn": 1, "wood": 5, "stone": 10}}))
	seen_file.close()
	var room: Node3D = (load(SCENE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "farm": read.farm, "farm_version": int(read.farm_version),
		"clock_offset": int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0), "item_names": names})
	room.bag_seen_path = seen_path
	router.stack.append(room)
	root.add_child(room)
	for i in 6: await process_frame
	var bar: UiQuickBar = room._bar
	_check(bar.bag_only and bar.blueprints == 0, "indoors the quick bar is the Bag end alone, no blueprint disc (LOCK-07)")
	bar.bag_requested.emit()
	for i in 2: await process_frame
	var bag: UiModalPanel = room._bag
	_check(bag != null and room.bag_tab == room.TAB_ITEMS, "the Bag end opens the bag on Items (%s)" % room.bag_tab)
	var tabs: UiPanelTabs = bag.tabs() as UiPanelTabs
	_check(tabs != null and tabs.count() == 2 and tabs.tab(0).text == "Items" and tabs.tab(1).text == "Blueprints"
		and tabs.selected == 0 and not bag.tag().visible, "Items · Blueprints tabs in the tag's place, Items selected")
	_check(not tabs.has_dot(1), "no dot on Blueprints: nothing can be placed indoors")
	_check(bag.hero == UiArt.HERO_BAG, "the farm bag's hero")
	var grid: GridContainer = bag.scroll_part().get_node("BagSlots")
	var ids := _slot_ids(grid)
	_check(ids.has("wood") and ids.has("crop_carrot") and not ids.has("blueprint_well") and not ids.has("blueprint_barn"),
		"Items: the materials and the crop, not the blueprints (%s)" % [ids])
	var dotted := ids.filter(func(id: String) -> bool: return (room._bag_slots[id] as UiBagSlot).is_new)
	dotted.sort()
	_check(dotted == ["crop_carrot", "stone"], "C-358: the farm's new-item dot on what grew or came since (%s)" % [dotted])
	await _wait_for(func(): return bag.frame.scale.is_equal_approx(Vector2.ONE) and bag.frame.modulate.a >= 1.0, 3.0)
	var frame: Rect2 = bag.frame.get_global_rect()
	var outside := []
	for id: String in room._bag_slots:
		var slot: UiBagSlot = room._bag_slots[id]
		var count: Rect2 = slot._qty.get_global_rect()
		if not slot.get_global_rect().grow(0.01).encloses(count) or frame.end.x - count.end.x < UiTokens.SIZE_PANEL_PAD - 0.01:
			outside.append("%s %s" % [slot._qty.text, count])
	_check(outside.is_empty() and room._bag_slots.stone._qty.text == "x12", "C-358: every count inside its slot, x12 too (%s)" % [outside])
	tabs.tab(1).pressed.emit()
	for i in 2: await process_frame
	var page: Control = room.blueprint_page
	_check(room.bag_tab == room.TAB_BLUEPRINTS and tabs.selected == 1 and page != null and page.is_visible_in_tree()
		and not bag.scroll_box().visible and not room._bag_line.visible and not room._eat.visible,
		"Blueprints: the book's page instead of the slots")
	var types: Array = page.entries.map(func(e): return e.type)
	# SEN-C-776: the bag's blueprints read as kept (the barn's claimed); the coop's is kept from the start, so it is listed too.
	_check(types == ["coop", "barn", "well"], "the farm's cards in the rules' order (%s)" % [types])
	var well: UiCommandButton = page.keys.get("well")
	var barn: UiCommandButton = page.keys.get("barn")
	_check(well != null and well.reason == "Place outdoors", "the well, placeable on the farm: Place outdoors (%s)" % (well.reason if well else "none"))
	# C-704 (SEN-Q-1125): the gap is not written on the key; indoors the gate `Place outdoors` comes first, the amber tile
	# (Timber named by the farm's table) shows what is short.
	var barn_wood: UiNeedTile = page.card_of("barn").find_child("Need_wood", true, false) if barn != null else null
	_check(barn != null and barn.reason == "Place outdoors" and barn_wood != null and barn_wood.item_name == "Oak Timber"
		and barn_wood.state() == UiNeedTile.State.SHORT,
		"the barn: Place outdoors, its Oak Timber tile amber (%s)" % (barn.reason if barn else "none"))
	var barn_entry: Dictionary = page.entries.filter(func(e): return e.type == "barn")[0]
	var materials: Array = barn_entry.materials.map(func(m): return m.name)
	_check(materials == ["Coins", "Oak Timber", "Stone"] and room.item_name("stone") == "Stone",
		"C-358: the barn's materials by the farm's table, the rest as the farm names them (%s)" % [materials])
	_check(page.arrange_key == null, "no Arrange indoors")
	var asked := []
	page.place_requested.connect(func(t: String): asked.append(t))
	well._on_pressed()
	for i in 2: await process_frame
	_check(asked.is_empty() and room.bag_open() and room.blueprint_page == page, "a tap on the grey key places nothing, the bag stays")
	var chinese := _cjk(_shown(room.get_node("RoomHud")))
	_check(chinese.is_empty(), "the tabs and the page stay English under a Chinese locale %s" % [chinese])
	tabs.tab(0).pressed.emit()
	for i in 2: await process_frame
	_check(room.bag_tab == room.TAB_ITEMS and bag.scroll_box().visible and room.blueprint_page == null, "Items again")
	_check(room.is_back_navigation_locked() and not room.bag_open() and bar.visible, "Back closes the bag, the Bag end is back")
	room.open_bag("", room.TAB_BLUEPRINTS)
	for i in 2: await process_frame
	_check(room.bag_tab == room.TAB_BLUEPRINTS and room.blueprint_page != null, "open_bag on Blueprints")
	room.show_bag_tab(room.TAB_ITEMS)
	_check(room._bag_slots.values().all(func(slot: UiBagSlot) -> bool: return not slot.is_new), "C-358: opened again, no dots")
	var recorded = JSON.parse_string(FileAccess.get_file_as_string(seen_path))
	_check(recorded is Dictionary and recorded.get(PARCEL, {}).get("stone") == 12.0 and recorded.get(PARCEL, {}).get("crop_carrot") == 2.0,
		"C-358: the bag's counts recorded in the farm's record for this parcel (%s)" % [recorded])
	room.close_bag()
	var pops: int = router.pops
	room.leave()
	_check(await _wait_for(func(): return router.pops == pops + 1, 5.0), "the door pops the room")
	read = store.read()
	read.farm.bag = kept_bag
	store._save(read.farm, int(read.farm_version))
	for i in 2: await process_frame

## A drag that starts on a recipe row scrolls the Cookbook and does not pick the row (V-860: rows ate the drag, only the
## gaps between them scrolled, the dishes below the fold were out of reach).
func _cookbook_drag(drawer: Control) -> void:
	var scroll: ScrollContainer = drawer.find_child("Scroll", true, false)
	var rows: Control = drawer.find_child("Recipes", true, false)
	_check(rows.size.y > scroll.size.y, "the Cookbook runs past the drawer (%.0f > %.0f)" % [rows.size.y, scroll.size.y])
	var picked: String = drawer.recipe
	await _drag(rows.get_child(2), Vector2(0, -minf(160.0, scroll.size.y * 0.6)))
	_check(scroll.scroll_vertical > 30, "a drag from a recipe row scrolls the Cookbook (%d px)" % scroll.scroll_vertical)
	_check(drawer.recipe == picked, "the drag does not pick the row it started on (%s)" % drawer.recipe)
	await _to_top(scroll)
	var row: Control = rows.get_child(2)
	await _drag(row, Vector2.ZERO)
	_check(drawer.recipe == row.id and row.id != picked, "a tap on a row still picks it (%s)" % drawer.recipe)
	drawer.select(picked)

## The same on Experiment, with a bag of every ingredient, on a phone's 360-wide screen: the grid takes the bags' slots
## in as many columns as fit, the drawer keeps the screen's width on both tabs (V-871: five columns pushed it past the
## screen); a drag from a slot scrolls and puts nothing in the pot, a tap puts one in.
func _experiment_drag() -> void:
	var rules := ParcelFarm.rules()
	var bag := {}
	for rec: Dictionary in rules.kitchen.recipes.values():
		for key: String in rec.items:
			for id in rules.kitchen.groups.get(key.substr(1), []) if key.begins_with("@") else [key]: bag[id] = 3
	var screen := Control.new()
	screen.size = Vector2(360, 640)
	root.add_child(screen)
	var drawer: Control = (load("res://scenes/dynamic_farm/cook_drawer.gd") as GDScript).new(300.0, rules, {"bag": bag})
	drawer.animate = false
	screen.add_child(drawer)
	for i in 3: await process_frame
	var cookbook_w: float = drawer.size.x
	drawer.set_tab(1)
	for i in 3: await process_frame
	var scroll: ScrollContainer = drawer.find_child("Scroll", true, false)
	var grid: GridContainer = drawer.find_child("Ingredients", true, false)
	# The grid's columns lie within the drawer's inner width (rows run on below, that is the scroll's).
	var fits := func() -> bool:
		var g := grid.get_global_rect()
		return g.position.x >= drawer.global_position.x + drawer.pad - 0.5 and g.end.x <= drawer.global_position.x + drawer.size.x - drawer.pad + 0.5
	_check(drawer.size.x == 360.0 and cookbook_w == 360.0 and grid.columns == 3,
		"360 wide: the drawer keeps the screen's width on both tabs, the grid takes 3 columns (%.0f / %.0f, %d)" % [cookbook_w, drawer.size.x, grid.columns])
	_check(fits.call() and _inside(drawer.find_child("Tabs", true, false), drawer)
		and _inside(drawer.cook_button, drawer), "the grid, the tabs and the key lie within the drawer")
	# C-262 (V-883): the columns are centred in the drawer, the room left over is the same on both sides.
	var margins := func(on: Control, d: Control) -> Vector2:
		var g := on.get_global_rect()
		return Vector2(g.position.x - d.global_position.x, d.global_position.x + d.size.x - g.end.x)
	var m: Vector2 = margins.call(grid, drawer)
	var bar := scroll.get_v_scroll_bar()
	var bar_w := bar.size.x if bar.visible else 0.0
	_check(absf(m.x - (m.y - bar_w)) <= 1.0 and m.x > drawer.pad + 8.0,
		"360 wide: the 3 columns are centred (left %.0f, right %.0f, scroll bar %.0f)" % [m.x, m.y, bar_w])
	var slot: UiBagSlot = grid.get_child(0)
	_check(slot.size == Vector2.ONE * UiTokens.SIZE_PANEL_SLOT and grid.get_theme_constant(&"h_separation") == UiTokens.SIZE_PANEL_SLOT_GAP,
		"the bags' slot and gap (%s)" % slot.size)
	_check(grid.size.y > scroll.size.y, "Experiment runs past the drawer (%.0f > %.0f)" % [grid.size.y, scroll.size.y])
	await _drag(grid.get_child(4), Vector2(0, -minf(160.0, scroll.size.y * 0.6)))
	_check(scroll.scroll_vertical > 30, "a drag from an ingredient scrolls Experiment (%d px)" % scroll.scroll_vertical)
	_check(drawer.mix.is_empty(), "the drag puts nothing in the pot (%s)" % [drawer.mix])
	await _to_top(scroll)
	await _drag(grid.get_child(4), Vector2.ZERO)
	_check(drawer.mix.size() == 1, "a tap on an ingredient still puts it in the pot (%s)" % [drawer.mix])
	screen.size = Vector2(640, 640)
	for i in 3: await process_frame
	_check(drawer.size.x == 640.0 and grid.columns == 7 and fits.call(),
		"640 wide: more columns, still within (%d)" % grid.columns)
	m = margins.call(grid, drawer)
	bar_w = bar.size.x if bar.visible else 0.0
	_check(absf(m.x - (m.y - bar_w)) <= 1.0, "640 wide: centred too (left %.0f, right %.0f)" % [m.x, m.y])
	screen.queue_free()
	# A few ingredients: at a 1080-wide phone's 360 the margins are equal, the slots the bags' size.
	screen = Control.new()
	screen.size = Vector2(360, 640)
	root.add_child(screen)
	drawer = (load("res://scenes/dynamic_farm/cook_drawer.gd") as GDScript).new(300.0, rules,
		{"bag": {"crop_carrot": 2, "crop_potato": 1, "wild_herb": 3, "crop_cabbage": 1, "egg": 2, "crop_wheat": 1}})
	drawer.animate = false
	screen.add_child(drawer)
	drawer.set_tab(1)
	for i in 3: await process_frame
	grid = drawer.find_child("Ingredients", true, false)
	bar = (drawer.find_child("Scroll", true, false) as ScrollContainer).get_v_scroll_bar()
	m = margins.call(grid, drawer)
	slot = grid.get_child(0)
	_check(grid.columns == 3 and grid.get_child_count() == 6 and absf(m.x - m.y) <= 1.0 and drawer.size.x == 360.0
		and slot.size == Vector2.ONE * UiTokens.SIZE_PANEL_SLOT,
		"6 ingredients at 360: %d columns, %d slots, scroll bar %s, left %.0f = right %.0f, slot %s, drawer %.0f"
		% [grid.columns, grid.get_child_count(), bar.visible, m.x, m.y, slot.size, drawer.size.x])
	screen.queue_free()

## C-262: a dish below the fold, last cooked: the new drawer opens on it, its row scrolled into view.
func _recipe_below_fold() -> void:
	var rules := ParcelFarm.rules()
	var ids: Array = rules.kitchen.recipes.keys()
	var screen := Control.new()
	screen.size = Vector2(360, 640)
	root.add_child(screen)
	var drawer: Control = (load("res://scenes/dynamic_farm/cook_drawer.gd") as GDScript).new(300.0, rules, {"bag": {}})
	drawer.animate = false
	var last: String = ids.back()
	drawer.show_recipe(last)
	screen.add_child(drawer)
	for i in 4: await process_frame
	var scroll: ScrollContainer = drawer.find_child("Scroll", true, false)
	var row: Control = drawer.find_child("Row_" + last, true, false)
	var view := scroll.get_global_rect()
	_check(drawer.recipe == last and row.selected and scroll.scroll_vertical > 0
		and row.get_global_rect().position.y >= view.position.y - 0.5 and row.get_global_rect().end.y <= view.end.y + 0.5,
		"the last row (%s) is picked and scrolled into view (%d px)" % [last, scroll.scroll_vertical])
	drawer.show_recipe("no_such_dish")
	_check(drawer.recipe == last, "an unknown dish keeps the pick")
	screen.queue_free()

## C-262: the bags' order: the farm's tools, seeds and crops first, then the rest as they came in; a bag whose keys come
## back sorted keeps it, one used up and gained again goes to the end.
func _bag_order() -> void:
	var ParcelItems: GDScript = load("res://modules/dynamic_farm/parcel_items.gd")  # at run time: P0's scripts need the autoloads
	ParcelItems.forget_bag_order()
	var first: Array = ParcelItems.bag_order({"dish_herbal_tea": 1, "wool": 2, "crop_carrot": 3, "egg": 1, "hoe_starter": 1})
	_check(first == ["hoe_starter", "crop_carrot", "dish_herbal_tea", "wool", "egg"], "lead first, then as they came: %s" % [first])
	var sorted: Array = ParcelItems.bag_order({"crop_carrot": 3, "egg": 1, "hoe_starter": 1, "wool": 1})
	_check(sorted == ["hoe_starter", "crop_carrot", "wool", "egg"], "sorted keys, the tea eaten: the rest stay (%s)" % [sorted])
	var back: Array = ParcelItems.bag_order({"crop_carrot": 3, "dish_herbal_tea": 1, "egg": 1, "hoe_starter": 1, "wool": 1, "milk": 0})
	_check(back == ["hoe_starter", "crop_carrot", "wool", "egg", "dish_herbal_tea"], "the tea again goes to the end, none of 0 (%s)" % [back])
	ParcelItems.forget_bag_order()

## The item ids the bag grid's filled slots show, in order.
func _slot_ids(grid: GridContainer) -> Array:
	var out: Array = []
	for slot: UiBagSlot in grid.get_children():
		if slot.is_queued_for_deletion(): continue
		if not slot.item.is_empty(): out.append(str(slot.item.id))
	return out

## A finger down on `from`, moved by `delta` over eight frames, lifted, as a phone sends it: each step the emulated
## mouse event, then the touch (Input's order with emulate_mouse_from_touch); touch emulation on, so a touch screen.
func _drag(from: Control, delta: Vector2) -> void:
	var emulate := Input.emulate_touch_from_mouse
	Input.emulate_touch_from_mouse = true
	var start := from.get_global_rect().get_center()
	_touch(start, true)
	for step in 8:
		var at := start + delta * float(step + 1) / 8
		var motion := InputEventMouseMotion.new()
		motion.position = at
		motion.global_position = at
		motion.relative = delta / 8
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion, true)
		var drag := InputEventScreenDrag.new()
		drag.position = at
		drag.relative = delta / 8
		root.push_input(drag, true)
		await process_frame
	_touch(start + delta, false)
	for i in 3: await process_frame
	Input.emulate_touch_from_mouse = emulate

## Lets the fling after a drag run out, then back to the top, laid out.
func _to_top(scroll: ScrollContainer) -> void:
	var last := -1
	var still := 0
	for i in 240:
		await process_frame
		still = still + 1 if scroll.scroll_vertical == last else 0
		if still == 3: break
		last = scroll.scroll_vertical
	scroll.scroll_vertical = 0
	for i in 2: await process_frame

## A short tap on the room's touchpad at `local` (its own coordinates): a finger down and up, as a phone sends it.
func _pad_tap(pad: Control, local: Vector2) -> void:
	for down in [true, false]:
		var touch := InputEventScreenTouch.new()
		touch.position = local
		touch.pressed = down
		pad._gui_input(touch)

func _touch(at: Vector2, down: bool) -> void:
	var press := InputEventMouseButton.new()
	press.position = at
	press.global_position = at
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = down
	root.push_input(press, true)
	var touch := InputEventScreenTouch.new()
	touch.position = at
	touch.pressed = down
	root.push_input(touch, true)

## The tap that collected the pot does not also dismiss the reveal it opened (W-849: a touch and its emulated mouse
## press arrive in one frame); a later tap does.
func _reveal_tap() -> void:
	var r: Control = (load("res://scenes/dynamic_farm/cook_reveal.gd") as GDScript).new("carrot_cake", 1, Vector2(180, 230))
	var sent := [0]
	r.dismissed.connect(func(): sent[0] += 1)
	root.add_child(r)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	r._gui_input(press)
	_check(sent[0] == 0, "the collecting tap's twin lands on the new reveal without dismissing it")
	await process_frame
	r._gui_input(press)
	_check(sent[0] == 1, "a later tap sends the plate on")
	r.queue_free()

## `inner`'s rect lies within `outer`'s, both laid out.
func _inside(inner: Control, outer: Control) -> bool:
	return inner.size.x > 0.0 and outer.get_global_rect().grow(0.5).encloses(inner.get_global_rect())

## WCAG contrast of two opaque colours.
func _contrast(a: Color, b: Color) -> float:
	var lum := func(c: Color) -> float:
		var ch := [c.r, c.g, c.b].map(func(v: float) -> float: return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4))
		return 0.2126 * ch[0] + 0.7152 * ch[1] + 0.0722 * ch[2]
	var la: float = lum.call(a)
	var lb: float = lum.call(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## The reveal's tier word reads on the dimmed scene: all three at least 3:1 on the scrimmed kitchen V-839 measured
## (#684830), on a dark outline.
func _reveal_tiers() -> void:
	var script: GDScript = load("res://scenes/dynamic_farm/cook_reveal.gd")
	for q in 3:
		var c: Color = script.tier_color(q)
		_check(_contrast(c, Color("684830")) >= 3.0, "the %s tier word is at least 3:1 on the dimmed scene (%.2f)" % [q, _contrast(c, Color("684830"))])
	var r: Control = script.new("carrot_cake", 0, Vector2(180, 230))
	root.add_child(r)
	var word := r.get_node("Tier") as Label
	_check(word.get_theme_constant(&"outline_size") > 0 and _contrast(word.get_theme_color(&"font_color"), word.get_theme_color(&"font_outline_color")) >= 7.0,
		"Normal on its dark outline")
	r.free()

## The order game's tray: every step and decoy has its own icon, none P0's stand-in sprout (V-839: Sugar, Oil and
## Cabbage were all the sprout).
func _tray_icons() -> void:
	var copy: GDScript = load("res://modules/dynamic_farm/kitchen_copy.gd")
	var sprout: Texture2D = load("res://assets/p0/icons/field.svg")
	var ids := ["water", "oil", "sugar", "salt", "crop_cabbage", "crop_potato", "crop_carrot", "crop_corn", "crop_wheat",
		"crop_pumpkin", "egg", "milk", "wild_herb"]
	var seen := {}
	for id: String in ids:
		var t: Texture2D = copy.item_icon(id)
		_check(t != null and t != sprout and not seen.has(t), "%s has its own icon in the tray" % id)
		seen[t] = id

## SEN-C-681: every dish shows its own SEN-C-680 art (icon_item_dish_<recipe>), the bag's `dish_<recipe>@good` the same;
## the three minigame marks are SEN-C-680's chips, not drawn.
func _dish_and_mark_art() -> void:
	var copy: GDScript = load("res://modules/dynamic_farm/kitchen_copy.gd")
	var glyphs: GDScript = load("res://scenes/dynamic_farm/cook_glyphs.gd")
	var seen := {}
	for recipe: String in copy.DISHES:
		var t: Texture2D = copy.dish_icon(recipe)
		# SEN-C-777: the three new dishes stand in with P0's mystery dish until their item art (another card).
		if recipe in ["lettuce_salad", "pea_soup", "beet_soup"]:
			_check(t != null and t.resource_path == "res://assets/p0/icons/dish_mystery.svg", "%s stands in with the mystery dish" % recipe)
			continue
		_check(t != null and t.resource_path == "res://assets/ui/v3/items/icon_item_dish_%s.png" % recipe and not seen.has(t)
			and copy.item_icon("dish_%s@good" % recipe) == t, "%s shows its own dish art" % recipe)
		seen[t] = recipe
	_check(copy.dish_icon("no_such_dish").resource_path.begins_with("res://assets/p0/icons/"), "an unknown recipe falls back to P0's mystery dish")
	for kind: String in ["order", "heat", "chop"]:
		var m: Texture2D = glyphs.game_icon(kind)
		_check(m != null and m.resource_path == "res://assets/ui/v3/color/icon_cook_%s.png" % kind, "the %s mark is SEN-C-680's chip" % kind)
	_check(glyphs.game_icon("nope") == null, "no mark for an unknown kind")

## One dish from compose to the bag: cook, the round plays itself, Done, wait, the clock moves past ready, collect,
## reveal, stash.
func _cook(room: Node, k: Node, store: RefCounted, recipe: String, kind: String) -> void:
	_check(await _wait_for(func(): return k.phase == k.Phase.COMPOSE and is_instance_valid(k.drawer), 10.0), "%s: the drawer is up" % recipe)
	var bag_before: Dictionary = room.farm.bag.duplicate()
	k.drawer.set_tab(0)
	k.drawer.select(recipe)
	_check(k.drawer.cook_reason() == "", "%s: Cook can go (%s)" % [recipe, k.drawer.cook_reason()])
	_check(k.card.result_title() != "" and k.chip.visible, "%s: the A′ card names the dish and its game's chip" % recipe)
	_check(await _wait_for(func(): return _inside(k.chip, k.card), 2.0), "%s: the chip sits inside the A′ card (V-839)" % recipe)
	k.drawer.cook_button.activated.emit()
	_check(await _wait_for(func(): return is_instance_valid(k.game)), "%s: the round starts" % recipe)
	if kind == "heat":
		var bar: Rect2 = k.game.thermometer_rect()
		var keys_top: float = (k.game.find_child("Heat_Off", true, false) as Control).position.y
		_check(bar.position.y > k.game.top_y + 34.0 and bar.end.y < keys_top and bar.size.y >= 120.0,
			"heat: the thermometer (%s) stays under the HUD and the stages (%.0f) and over the keys (%.0f) (V-839)" % [bar, k.game.top_y, keys_top])
	var pot: Dictionary = Kitchen.pot_on(room.farm, 1)
	_check(pot.get("game", {}).get("kind") == kind and pot.recipe == recipe, "%s: the server's pot plays %s" % [recipe, kind])
	_check(room.farm.bag.hash() != bag_before.hash(), "%s: the ingredients were taken" % recipe)
	_check(await _wait_for(func(): return k.phase == k.Phase.WAIT, 30.0), "%s: the round ends, Done!, the pot waits" % recipe)
	await _wait_for(func(): return not room.busy)
	pot = Kitchen.pot_on(room.farm, 1)
	_check(pot.get("inputs") is Array and not (pot.inputs as Array).is_empty(), "%s: the round's inputs are in the save" % recipe)
	_check(await _wait_for(func(): return is_instance_valid(k.chip) and k.chip.visible and _inside(k.chip, k.card), 2.0),
		"%s: waiting, the chip sits inside the card" % recipe)
	var want := CookGames.judge(pot.game, pot.inputs)
	clock[0] += int(pot.ready_at) + 10 - int(store.now_ms.call())
	room.clock_offset = int(store.now_ms.call()) - int(Time.get_unix_time_from_system() * 1000.0)
	k.collect()
	_check(await _wait_for(func(): return k.phase == k.Phase.REVEAL), "%s: collecting reveals the dish" % recipe)
	var dish := Kitchen.dish_id(recipe, int(want.tier))
	_check(int(room.farm.bag.get(dish, 0)) >= 1 and int(k.reveal.quality) == int(want.tier),
		"%s: the dish is the server's replay (%s), the reveal shows it" % [recipe, dish])
	_check(int(want.tier) >= 1, "%s: a sharp hand cooks at least Good (%d)" % [recipe, int(want.tier)])
	k.reveal.dismiss()
	await _wait_for(func(): return k.phase == k.Phase.COMPOSE, 5.0)
	# C-262 (V-850): the drawer comes back on the dish just cooked, not on the first row.
	_check(is_instance_valid(k.drawer) and k.drawer.tab == 0 and k.drawer.recipe == recipe and k.drawer._rows[recipe].selected,
		"%s: after collecting, Cookbook is still on it" % recipe)
