extends GdUnitTestSuite
## SEN-C-508: the shop in the dressing room (SEN-C-502 scheme A, the owner's Q-816) against a stand-in of the server's
## wardrobe (SEN-C-507: GET /parcels/mine/wardrobe, the `buy` and `save_outfit` commands). The server is the authority:
## the coins and what the player owns change only with its answers; a refusal or no answer changes nothing.

const SCENE := "res://scenes/dressing_room/dressing_room.tscn"
const WardrobeShop = preload("res://modules/avatar/wardrobe_shop.gd")
const PartsPanel = preload("res://scenes/dressing_room/parts_panel.gd")

const BACKPACK := "backpack1"   # an effect part (tier 1)
const GLASSES := "glass10"
const MASK := "mask10"
const HAIR := "hairhat21"
const SHOES := "shoes39"

var _saved_base_dir: String
var _saved_user_id: String
var _saved_navigation_pending: bool
var _saved_owned: Dictionary

## The server's side: coins, bought parts, the farm's version, the saved outfit, what is on sale; `offline` drops every
## request; `log` keeps each request's commands.
class FakeServer:
	var coins := 1000
	var bought := {}
	var version := 3
	var outfit = null
	var prices := {BACKPACK: 650, GLASSES: 120, MASK: 90, HAIR: 60}
	var offline := false
	var conflict_once := false
	var log: Array = []

	func request(method: String, path: String, body: Variant) -> Dictionary:
		await Engine.get_main_loop().process_frame
		log.append([method, path, body])
		if offline: return {"ok": false, "transport": false, "json": {}}
		if method == "GET": return {"ok": true, "json": {"bought": bought.duplicate(), "coins": coins,
			"shop": prices.keys().map(func(p): return {"part": p, "price": prices[p], "owned": bought.has(p)}),
			"outfit": outfit, "farm_version": version}}
		if conflict_once:
			conflict_once = false
			version += 1
			return _refuse("VERSION_CONFLICT", {})
		if int(body.base_version) != version: return _refuse("VERSION_CONFLICT", {})
		var c := coins
		var b := bought.duplicate()
		for cmd in body.commands:
			if cmd.type == "buy":
				if not prices.has(cmd.item): return _refuse("NOT_FOR_SALE", {"item": cmd.item})
				if b.has(cmd.item): return _refuse("PART_OWNED", {"item": cmd.item})
				if c < prices[cmd.item]: return _refuse("NOT_ENOUGH_COINS", {"coins": c, "need": prices[cmd.item]})
				c -= prices[cmd.item]
				b[cmd.item] = 1
			elif cmd.type == "save_outfit":
				var missing: Array = []
				for slot in cmd.appearance.slots:
					var id := str(cmd.appearance.slots[slot])
					if id != "" and Avatar.catalog.is_unreleased(id) and not b.has(id): missing.append(id)
				if not missing.is_empty(): return _refuse("PART_NOT_OWNED", {"parts": missing})
				outfit = cmd.appearance
		coins = c
		bought = b
		version += 1
		return {"ok": true, "json": {"parcel": _parcel()}}

	func _refuse(code: String, detail: Dictionary) -> Dictionary:
		return {"ok": false, "json": {"code": code, "detail": detail, "parcel": _parcel()}}

	func _parcel() -> Dictionary:
		return {"farm_version": version, "farm": {"coins": coins, "parts_bought": bought.duplicate()}}

	func commands() -> Array:
		return log.filter(func(e): return e[0] == "POST").map(func(e): return e[2].commands)

func before_test() -> void:
	_saved_base_dir = Avatar.store.base_dir
	_saved_user_id = Avatar.user_id
	_saved_navigation_pending = AppRouter._navigation_pending
	_saved_owned = Avatar.owned_parts.duplicate()
	Avatar.store.base_dir = "user://test_dressing_shop"
	Avatar.user_id = "shop_user"
	var d := DirAccess.open("user://")
	if d and d.dir_exists("test_dressing_shop"):
		for f in DirAccess.get_files_at("user://test_dressing_shop"): d.remove("test_dressing_shop/" + f)
	Avatar.set_owned_parts([])
	assert_int(Avatar.save_outfit(Avatar.slot_table.default_config())).is_equal(OK)
	AppRouter._navigation_pending = true   # Done / Discard leave through the router: keep the room

func after_test() -> void:
	Avatar.set_owned_parts([])
	Avatar.store.base_dir = _saved_base_dir
	Avatar.user_id = _saved_user_id
	Avatar.owned_parts = _saved_owned
	AppRouter._navigation_pending = _saved_navigation_pending

func _room(server: FakeServer, size := Vector2i(360, 640)) -> Node:
	var viewport := SubViewport.new()
	viewport.size = size
	viewport.handle_input_locally = true
	add_child(auto_free(viewport))
	var room := (load(SCENE) as PackedScene).instantiate()
	var shop := WardrobeShop.new()
	shop.request = server.request
	room.shop = shop
	viewport.add_child(room)
	room.safe_area.apply_margins(Rect2i(), size, Vector2(size))
	await _idle(room)
	for i in 120:
		if shop.state != WardrobeShop.State.LOADING: break
		await get_tree().process_frame
	return room

func _idle(room: Node) -> void:
	for i in 900:
		if not room.rig.is_busy(): break
		await get_tree().process_frame
	for i in 3: await get_tree().process_frame

func _frames(n := 20) -> void:
	for i in n: await get_tree().process_frame

func _cell(room: Node, part: String):
	return room.parts_panel.choice_buttons().get(part)

func _sub_labels(panel) -> Array:
	return panel.subs.tabs().map(func(b): return (b.find_child("Title", true, false) as Label).text)

func _toasts(room: Node) -> Array:
	return room.feedback_toasts().map(func(t): return (t as UiBarToast).text)

func _try_on(room: Node, slot: StringName, part: String) -> void:
	room.parts_panel._show_slot(slot)
	await _frames(2)
	room.parts_panel._select_part(slot, part)
	await _idle(room)

func test_grid_shows_owned_first_then_on_sale_with_prices_and_effect_badge() -> void:
	var server := FakeServer.new()
	server.coins = 300
	var room: Node = await _room(server)
	var panel = room.parts_panel
	assert_bool(room.coins_pill.visible).is_true()
	assert_str(room.coins_pill.text).is_equal("300")
	# Bags now has its sub-categories (a backpack is on sale) and the sheet stands at its most
	panel._show_slot(&"backpack")
	await _frames(4)
	assert_object(panel.subs).is_not_null()
	var labels: Array = _sub_labels(panel)
	assert_array(labels).contains_exactly(["Sling", "Backpack"])
	assert_bool(panel.wants_tall()).is_true()
	assert_float(room.sheet_height()).is_equal(300.0)
	var cell = _cell(room, BACKPACK)
	assert_object(cell).is_not_null()
	assert_int(cell.price).is_equal(650)
	assert_bool(cell.effect).is_true()
	assert_bool(cell.short).is_true()   # 300 coins: the price in deep orange, still free to try
	assert_bool(panel.owned_toggle.visible).is_true()
	# Glasses: the builtin ones first, the one on sale last with its price, not short
	panel._show_slot(&"glass")
	await _frames(4)
	var ids: Array = panel.grid.get_children().map(func(c): return str(c.get_meta(&"part_id")))
	assert_str(ids[0]).is_equal("")   # None
	assert_str(ids.back()).is_equal(GLASSES)
	assert_int(_cell(room, GLASSES).price).is_equal(120)
	assert_bool(_cell(room, GLASSES).short).is_false()
	assert_bool(_cell(room, GLASSES).effect).is_false()
	for id in ids.slice(1, ids.size() - 1): assert_int(_cell(room, id).price).is_equal(0)
	var subs: Array = _sub_labels(panel)
	assert_array(subs).contains_exactly(["Glasses", "Masks"])
	assert_str(panel.title.text).is_equal("Accessories")
	# Owned: only the player's own
	panel.owned_toggle.button_pressed = true
	await _frames(2)
	assert_object(_cell(room, GLASSES)).is_null()
	panel.owned_toggle.button_pressed = false
	await _frames(2)
	assert_object(_cell(room, GLASSES)).is_not_null()

func test_no_shop_without_a_server_keeps_the_old_room() -> void:
	var room := (load(SCENE) as PackedScene).instantiate()
	add_child(auto_free(room))
	await _idle(room)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.NONE)
	assert_bool(room.coins_pill.visible).is_false()
	room.parts_panel._show_slot(&"messengerBag")
	await _frames(2)
	assert_object(room.parts_panel.subs).is_null()   # only Sling shows: no sub-category row
	assert_bool(room.parts_panel.owned_toggle.visible).is_false()

func test_thumbnails_pose_parts_on_the_rooms_rig() -> void:
	## SEN-C-571：骨骼挂点的件按这副骨架上的挂法摆好再拍，不然 Shoulder、Waist、Sling 的件拍成侧面。
	var room := (load(SCENE) as PackedScene).instantiate()
	add_child(auto_free(room))
	await _idle(room)
	assert_object(room.parts_panel.thumbnailer.skeleton).is_same(room.rig.skeleton)
	assert_object(room.rig.skeleton).is_not_null()

func test_try_on_then_buy_on_the_spot() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"backpack", BACKPACK)
	# free to try: the figure wears it, the bar offers it, nothing was sent
	assert_str(room.rig.desired_part(&"backpack")).is_equal(BACKPACK)
	assert_str(room.bar_part).is_equal(BACKPACK)
	assert_bool(room.buy_bar.visible).is_true()
	assert_str(room.buy_bar.price_label.text).is_equal("650")
	assert_bool(room.buy_bar.effect_tag.visible).is_true()
	assert_array(server.commands()).is_empty()
	room.buy_bar.buy_button.pressed.emit()
	await _frames(2)
	var d: Control = room.shop_dialog
	assert_object(d).is_not_null()
	assert_str(d.title_label.text).is_equal("Buy %s?" % PartsPanel.part_label(&"backpack", BACKPACK))
	assert_str(d.primary_text()).is_equal("Buy · 650")
	assert_bool(d.balance.visible).is_true()
	assert_str(d.balance_label.text).is_equal("1000  →  350")
	assert_object(d.effect_tag).is_not_null()
	d.primary.emit()
	await _frames(10)
	assert_array(server.commands()).is_equal([[{"type": "buy", "item": BACKPACK, "count": 1}]])
	assert_int(server.coins).is_equal(350)
	assert_int(room.shop.coins).is_equal(350)
	assert_bool(room.shop.owns(BACKPACK)).is_true()
	assert_bool(Avatar.owns_part(BACKPACK)).is_true()
	assert_object(room.shop_dialog).is_null()
	assert_str(room.bar_part).is_equal("")
	assert_array(_toasts(room)).contains(["%s is yours" % PartsPanel.part_label(&"backpack", BACKPACK)])
	assert_int(_cell(room, BACKPACK).price).is_equal(0)   # owned: no tag
	await get_tree().create_timer(0.6).timeout   # the coins roll (M-07, 400)
	assert_str(room.coins_pill.text).is_equal("350")
	# Done saves it (server first, then here) and it comes back after a restart
	room._on_done()
	await _frames(20)
	assert_dict(server.outfit.slots).contains_key_value("backpack", BACKPACK)
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"backpack"]).is_equal(BACKPACK)
	Avatar.owned_parts.clear()
	Avatar._owned_read = false   # a fresh start reads what this phone kept
	assert_str(Avatar.load_outfit().slots[&"backpack"]).is_equal(BACKPACK)

func test_short_of_coins_asks_nothing_of_the_server() -> void:
	var server := FakeServer.new()
	server.coins = 583
	var room: Node = await _room(server)
	await _try_on(room, &"backpack", BACKPACK)
	room._ask_buy(BACKPACK)
	await _frames(2)
	var d: Control = room.shop_dialog
	assert_bool(d.primary_button.disabled).is_true()
	assert_str(d.primary_text()).is_equal("Need 67 more coins")
	assert_bool(d.balance.visible).is_false()   # V-1782: no negative balance line
	d.primary_button.pressed.emit()
	await _frames(5)
	assert_array(server.commands()).is_empty()
	assert_int(server.coins).is_equal(583)
	assert_bool(room.shop.owns(BACKPACK)).is_false()

func test_server_refusing_for_coins_changes_nothing() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	server.coins = 50   # spent elsewhere since the room read it
	room._ask_buy(GLASSES)
	await _frames(2)
	room.shop_dialog.primary.emit()
	await _frames(10)
	assert_int(server.coins).is_equal(50)
	assert_bool(server.bought.has(GLASSES)).is_false()
	assert_int(room.shop.coins).is_equal(50)
	assert_bool(room.shop.owns(GLASSES)).is_false()
	assert_str(room.shop_dialog.primary_text()).is_equal("Need 70 more coins")

func test_network_failure_keeps_everything_and_can_retry() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	room._ask_buy(GLASSES)
	await _frames(2)
	server.offline = true
	room.shop_dialog.primary.emit()
	await _frames(10)
	assert_int(server.coins).is_equal(1000)
	assert_bool(room.shop.owns(GLASSES)).is_false()
	assert_int(room.shop.coins).is_equal(1000)
	assert_object(room.shop_dialog).is_not_null()   # stays to try again
	assert_bool(room.shop_dialog.primary_button.disabled).is_false()
	assert_array(_toasts(room)).contains(["Couldn't buy. Try again."])
	server.offline = false
	room.shop_dialog.primary.emit()
	await _frames(10)
	assert_int(server.coins).is_equal(880)
	assert_bool(room.shop.owns(GLASSES)).is_true()

func test_done_with_unbought_parts_asks_and_save_without_them() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	await _try_on(room, &"mask", MASK)
	room._on_done()
	await _frames(10)
	var d: Control = room.shop_dialog
	assert_object(d).is_not_null()
	assert_str(d.title_label.text).is_equal("Buy and save?")
	assert_array(d.row_parts()).contains_exactly_in_any_order([GLASSES, MASK])
	assert_str(d.primary_text()).is_equal("Buy & save · 210")
	assert_str(d.secondary_button.text).is_equal("Save without them")
	assert_array(server.commands()).is_empty()
	d.secondary.emit()
	await _frames(30)
	# taken off, saved without them on the server and here; nothing bought
	assert_int(server.coins).is_equal(1000)
	assert_str(str(server.outfit.slots.glass)).is_equal("")
	assert_str(str(server.outfit.slots.mask)).is_equal("")
	var saved := Avatar.store.load_outfit(Avatar.user_id)
	assert_str(String(saved.slots.get(&"glass", ""))).is_equal("")
	assert_str(String(saved.slots.get(&"mask", ""))).is_equal("")

func test_buy_and_save_is_one_batch() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	room._on_done()
	await _frames(10)
	room.shop_dialog.primary.emit()
	await _frames(30)
	var batches := server.commands()
	assert_int(batches.size()).is_equal(1)
	assert_str(batches[0][0].type).is_equal("buy")
	assert_str(batches[0][1].type).is_equal("save_outfit")
	assert_int(server.coins).is_equal(880)
	assert_str(str(server.outfit.slots.glass)).is_equal(GLASSES)
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"glass"]).is_equal(GLASSES)

func test_save_refused_or_lost_saves_nothing_here() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	var target := ""
	for meta in Avatar.catalog.parts_for_slot(&"cloth"):
		if meta.id != room.rig.desired_part(&"cloth"):
			target = meta.id
			break
	room.rig.equip(&"cloth", target)
	await _idle(room)
	server.offline = true
	room._on_done()
	await _frames(20)
	assert_array(_toasts(room)).contains(["Couldn't save. Try again."])
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"]).is_equal(Avatar.slot_table.default_config().slots[&"cloth"])
	assert_bool(room._committing).is_false()
	# the server says a part is not owned (it was bought on another phone and refunded… or this phone's list is stale):
	# the question comes, nothing is saved
	server.offline = false
	room.shop.bought[GLASSES] = true   # stale: this phone thinks it owns it
	room.rig.equip(&"glass", GLASSES)
	await _idle(room)
	room._on_done()
	await _frames(20)
	assert_object(room.shop_dialog).is_not_null()
	assert_array(room.shop_dialog.row_parts()).contains_exactly([GLASSES])
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"]).is_equal(Avatar.slot_table.default_config().slots[&"cloth"])

func test_leaving_with_unbought_parts_lists_them_and_discard_keeps_the_saved_look() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	assert_bool(room.is_back_navigation_locked()).is_true()
	var d: Control = room.shop_dialog
	assert_object(d).is_not_null()
	assert_object(room.leave_confirm).is_null()
	assert_str(d.title_label.text).is_equal("Save your new look?")
	assert_str(d.primary_text()).is_equal("Buy & save · 120")
	assert_str(d.secondary_button.text).is_equal("Discard")
	assert_bool(d.secondary_button.get_theme_color(&"font_color").is_equal_approx(UiTokens.COLOR_ACTION_DANGER)).is_true()
	d.secondary.emit()
	await _frames(5)
	assert_array(server.commands()).is_empty()
	assert_str(String(Avatar.load_outfit().slots.get(&"glass", ""))).is_equal("")

func test_shop_that_cannot_load_says_so_and_retries() -> void:
	var server := FakeServer.new()
	server.offline = true
	var room: Node = await _room(server)
	await _frames(5)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.FAILED)
	assert_bool(room.coins_pill.visible).is_false()
	assert_array(_toasts(room)).contains(["Couldn't load the shop."])
	# dressing goes on; the line stays when a part is chosen
	room.parts_panel._select_part(&"hairHat", Avatar.catalog.parts_for_slot(&"hairHat")[1].id)
	await _frames(5)
	assert_array(_toasts(room)).contains(["Couldn't load the shop."])
	server.offline = false
	var retry := room.toast_layer.find_child("Retry", true, false) as Button
	assert_object(retry).is_not_null()
	retry.pressed.emit()
	await _frames(10)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.READY)
	assert_bool(room.coins_pill.visible).is_true()

## SEN-C-567 (V-1963): offline when the room opened, Done saved here alone and the server's outfit stayed as it was.
## Now Done reads the shop again first; still no answer, it saves nothing, as when the save itself gets none.
func test_done_with_the_shop_unread_saves_nothing_until_the_server_has() -> void:
	var server := FakeServer.new()
	server.offline = true
	var room: Node = await _room(server)
	await _frames(5)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.FAILED)
	var before := String(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"])
	var target := ""
	for meta in Avatar.catalog.parts_for_slot(&"cloth"):
		if meta.id != before and Avatar.owns_part(meta.id):
			target = meta.id
			break
	assert_str(target).is_not_empty()
	room.rig.equip(&"cloth", target)
	await _idle(room)
	room._on_done()
	await _frames(20)
	assert_array(_toasts(room)).contains(["Couldn't save. Try again."])
	assert_array(_toasts(room)).contains(["Couldn't load the shop."])
	assert_int(server.log.filter(func(e): return e[0] == "GET").size()).is_equal(2)   # read again on Done
	assert_array(server.commands()).is_empty()
	assert_object(server.outfit).is_null()
	assert_str(String(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"])).is_equal(before)
	assert_bool(room._committing).is_false()
	assert_str(room.done_button.text).is_equal("Done")
	assert_str(room.rig.desired_part(&"cloth")).is_equal(target)   # the draft stays to try again
	# back online: Done reads the shop, saves on the server, then here; the `Couldn't load` line goes
	server.offline = false
	room._on_done()
	await _frames(30)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.READY)
	assert_array(_toasts(room)).not_contains(["Couldn't load the shop."])
	assert_str(str(server.outfit.slots.cloth)).is_equal(target)
	assert_str(String(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"])).is_equal(target)

## SEN-C-567 with SEN-C-552: no look saved here and the shop unread; back online, Done's own reading brings the server's
## look (the slot changed meanwhile kept) and saves that.
func test_done_reading_the_shop_again_takes_the_servers_look_to_a_phone_with_none() -> void:
	_forget_saved_look()
	var server := FakeServer.new()
	var cloth := _builtin(&"cloth")
	server.outfit = _appearance({&"cloth": cloth})
	server.offline = true
	var room: Node = await _room(server)
	await _frames(5)
	var hair := _builtin(&"hairHat")
	await _try_on(room, &"hairHat", hair)
	room._on_done()
	await _frames(20)
	assert_array(_toasts(room)).contains(["Couldn't save. Try again."])
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()
	server.offline = false
	room._on_done()
	await _frames(40)
	assert_str(str(server.outfit.slots.cloth)).is_equal(cloth)
	assert_str(str(server.outfit.slots.hairHat)).is_equal(hair)
	var saved := Avatar.store.load_outfit(Avatar.user_id)
	assert_str(String(saved.slots[&"cloth"])).is_equal(cloth)
	assert_str(String(saved.slots[&"hairHat"])).is_equal(hair)

func test_a_stale_version_is_sent_again_once() -> void:
	var server := FakeServer.new()
	var shop := WardrobeShop.new()
	shop.request = server.request
	assert_bool(await shop.fetch()).is_true()
	server.conflict_once = true
	var r: Dictionary = await shop.buy(GLASSES)
	assert_bool(r.ok).is_true()
	assert_int(server.commands().size()).is_equal(2)
	assert_int(shop.coins).is_equal(880)
	assert_int(shop.farm_version).is_equal(server.version)

## W-1782 (V-1816): Done's save popped the room inside the server's answer, and the shop's `changed` had queued a
## placement that ran once the room was out of the tree — with no viewport, the release build crashed (SIGSEGV). Out
## of the tree, nothing the shop or a resize sets off may reach for the viewport.
func test_nothing_reaches_for_the_viewport_once_the_room_is_out_of_the_tree() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	var parent := room.get_parent()
	room._on_shop_changed()   # queues a deferred placement, as the save's answer does
	parent.remove_child(room)   # AppRouter.pop_instance: out of the tree at once, freed at the frame's end
	room.shop.changed.emit()
	room._place_coins()
	room._place_bar()
	room._reframe(true)
	room.parts_panel._on_shop_changed()
	assert_float(room.sheet_height()).is_greater(0.0)
	await _frames(5)
	assert_bool(room.is_inside_tree()).is_false()
	room.free()

## V-1815 ①: a Buy & save that went through on the server but whose answer was lost: sent again, the server refuses
## the buy (PART_OWNED); the room takes the server's list and saves without buying again.
func test_buy_and_save_already_bought_saves_without_buying_again() -> void:
	var server := FakeServer.new()
	var room: Node = await _room(server)
	await _try_on(room, &"glass", GLASSES)
	room._on_done()
	await _frames(10)
	server.bought[GLASSES] = 1   # the first try went through, its answer never came
	server.coins = 880
	room.shop_dialog.primary.emit()
	await _frames(40)
	var batches := server.commands()
	assert_int(batches.size()).is_equal(2)
	assert_array(batches[1].map(func(c): return c.type)).contains_exactly(["save_outfit"])
	assert_int(server.coins).is_equal(880)
	assert_str(str(server.outfit.slots.glass)).is_equal(GLASSES)
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"glass"]).is_equal(GLASSES)

## V-1819 (SEN-C-502 A-7 ⑭): Save without them puts back what was saved in those slots — the saved hair (not the
## default one), the saved builtin glasses, an owned saved backpack — and empties a slot only where nothing was saved.
func test_save_without_them_puts_back_the_last_saved_parts() -> void:
	var server := FakeServer.new()
	server.bought[BACKPACK] = 1
	var hairs: Array = Avatar.catalog.parts_for_slot(&"hairHat")
	var glasses: Array = Avatar.catalog.parts_for_slot(&"glass")
	var saved := Avatar.slot_table.default_config()
	saved.slots[&"hairHat"] = hairs[1].id
	saved.slots[&"glass"] = glasses[0].id
	saved.slots[&"backpack"] = BACKPACK
	Avatar.set_owned_parts([BACKPACK])
	assert_int(Avatar.save_outfit(saved)).is_equal(OK)
	var room: Node = await _room(server)
	assert_str(room.rig.desired_part(&"backpack")).is_equal(BACKPACK)
	await _try_on(room, &"hairHat", HAIR)
	await _try_on(room, &"glass", GLASSES)
	await _try_on(room, &"mask", MASK)
	room._on_done()
	await _frames(10)
	assert_array(room.shop_dialog.row_parts()).contains_exactly_in_any_order([HAIR, GLASSES, MASK])
	room.shop_dialog.secondary.emit()
	await _frames(40)
	assert_int(server.coins).is_equal(1000)
	assert_str(str(server.outfit.slots.hairHat)).is_equal(hairs[1].id)
	assert_str(str(server.outfit.slots.glass)).is_equal(glasses[0].id)
	assert_str(str(server.outfit.slots.backpack)).is_equal(BACKPACK)
	assert_str(str(server.outfit.slots.mask)).is_equal("")
	var local := Avatar.store.load_outfit(Avatar.user_id)
	assert_str(String(local.slots[&"hairHat"])).is_equal(hairs[1].id)
	assert_str(String(local.slots[&"glass"])).is_equal(glasses[0].id)
	assert_str(String(local.slots[&"backpack"])).is_equal(BACKPACK)

## SEN-C-552 (SEN-C-510 R3/R4): a phone with no look of its own saved (a new install, another phone) dresses in the
## look the server keeps, bought parts and all, and Done saves on top of it, not of the default look.
func test_a_phone_with_no_look_saved_starts_from_the_servers() -> void:
	_forget_saved_look()
	var server := FakeServer.new()
	server.bought = {GLASSES: 1}
	var cloth := _builtin(&"cloth")
	server.outfit = _appearance({&"glass": GLASSES, &"cloth": cloth})
	var room: Node = await _room(server)
	await _idle(room)
	assert_str(room.rig.desired_part(&"glass")).is_equal(GLASSES)
	assert_str(room.rig.desired_part(&"cloth")).is_equal(cloth)
	assert_bool(room.has_changes()).is_false()
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"]).is_equal(cloth)
	var hair := _builtin(&"hairHat")
	await _try_on(room, &"hairHat", hair)
	room._on_done()
	await _frames(20)
	assert_str(str(server.outfit.slots.glass)).is_equal(GLASSES)
	assert_str(str(server.outfit.slots.cloth)).is_equal(cloth)
	assert_str(str(server.outfit.slots.hairHat)).is_equal(hair)

## SEN-C-552: with no look saved here and the shop not read, the server's look is not known: Done saves nothing (here
## or there). Read again, the figure takes the server's look, keeping the slot changed meanwhile.
func test_no_look_saved_and_the_shop_unread_saves_nothing() -> void:
	_forget_saved_look()
	var server := FakeServer.new()
	var cloth := _builtin(&"cloth")
	server.outfit = _appearance({&"cloth": cloth})
	server.offline = true
	var room: Node = await _room(server)
	await _frames(5)
	assert_int(room.shop.state).is_equal(WardrobeShop.State.FAILED)
	var hair := _builtin(&"hairHat")
	await _try_on(room, &"hairHat", hair)
	room._on_done()
	await _frames(20)
	assert_array(_toasts(room)).contains(["Couldn't save. Try again."])
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()
	assert_array(server.commands()).is_empty()
	assert_bool(room._committing).is_false()
	server.offline = false
	room._load_shop()
	await _frames(10)
	await _idle(room)
	assert_str(room.rig.desired_part(&"cloth")).is_equal(cloth)
	assert_str(room.rig.desired_part(&"hairHat")).is_equal(hair)
	room._on_done()
	await _frames(20)
	assert_str(str(server.outfit.slots.cloth)).is_equal(cloth)
	assert_str(str(server.outfit.slots.hairHat)).is_equal(hair)
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"]).is_equal(cloth)

## SEN-C-552: a look saved on this phone stays, whatever the server keeps (the room as before).
func test_a_look_saved_here_stays_over_the_servers() -> void:
	var server := FakeServer.new()
	server.outfit = _appearance({&"cloth": _builtin(&"cloth")})
	var room: Node = await _room(server)
	var fallback: String = Avatar.slot_table.default_config().slots[&"cloth"]
	assert_str(room.rig.desired_part(&"cloth")).is_equal(fallback)
	assert_str(Avatar.store.load_outfit(Avatar.user_id).slots[&"cloth"]).is_equal(fallback)
	assert_bool(room.has_changes()).is_false()

func _forget_saved_look() -> void:
	DirAccess.remove_absolute(Avatar.store._path_for(Avatar.user_id))
	assert_bool(Avatar.store.has_outfit(Avatar.user_id)).is_false()

## A builtin part of `slot` other than its default one.
func _builtin(slot: StringName) -> String:
	var fallback: String = Avatar.slot_table.default_config().slots.get(slot, "")
	for meta in Avatar.catalog.parts_for_slot(slot):
		if not meta.unreleased and meta.id != fallback: return meta.id
	return ""

func _appearance(parts: Dictionary) -> Dictionary:
	var cfg := Avatar.slot_table.default_config()
	for slot in parts: cfg.slots[slot] = parts[slot]
	return WardrobeShop.appearance(cfg)

## SEN-C-554 (C-510 on a 1600 × 2560 tablet): shoes on sale tried on were under the buy bar, only their toes showing. While
## the bar is up the camera frames the figure above it; the bar gone, it frames down to the sheet again. The tablet's
## 400 × 640 and a tall phone's 360 × 800 (UI units), and the design's 360 × 640.
func test_shoes_tried_on_stand_clear_of_the_buy_bar() -> void:
	var shoe := SHOES
	assert_bool(Avatar.catalog.is_unreleased(shoe)).is_true()
	var owned_shoe: String = Avatar.catalog.parts_for_slot(&"shoes").filter(func(m): return not Avatar.catalog.is_unreleased(m.id))[1].id
	for size in [Vector2i(400, 640), Vector2i(360, 800), Vector2i(360, 640)]:
		var server := FakeServer.new()
		server.prices[shoe] = 80
		var room: Node = await _room(server, size)
		await _try_on(room, &"shoes", shoe)
		await get_tree().create_timer(0.5).timeout   # the push-in (0.35)
		assert_str(room.bar_part).is_equal(shoe)
		var bar_top: float = room.buy_bar.get_global_rect().position.y
		var sheet_top: float = (room.drawer as Control).get_global_rect().position.y
		assert_float(bar_top).is_less(sheet_top)
		var feet: Vector2 = room.cam.unproject_position(Vector3.ZERO)
		assert_float(feet.y).override_failure_message("%s: the feet at %.1f, the bar from %.1f" % [size, feet.y, bar_top]).is_less_equal(bar_top)
		# an owned pair: the bar goes and the framing comes back down to the sheet
		room.parts_panel._select_part(&"shoes", owned_shoe)
		await _idle(room)
		await get_tree().create_timer(0.5).timeout
		assert_str(room.bar_part).is_equal("")
		var down: Vector2 = room.cam.unproject_position(Vector3.ZERO)
		assert_float(down.y).is_greater(bar_top)
		assert_float(down.y).is_less_equal(sheet_top)

## SEN-C-615 (the owner's C-611, attachment-6283: Outfits zoomed in, the outfit's lower half under the buy bar and the
## head up against the top bar): with the bar up, each close framing shows its whole part, every corner of its box
## between the top bar's foot and the bar's top, BAR_FIT_MARGIN clear, and inside the screen's sides. The bar gone, the
## close framing is the one it was before the part was tried on (the plain framing, unchanged by SEN-C-615).
func test_close_framings_fit_the_whole_part_between_the_top_bar_and_the_buy_bar() -> void:
	var cloths: Array = PartsPanel.pack_parts(&"cloth")   # the outfits on sale (attachment-6283's Outfit 73 is one)
	assert_array(cloths).is_not_empty()
	var cloth: String = cloths[0].id
	var cases := [[&"hairHat", HAIR, DressingCamera.Region.HEAD], [&"cloth", cloth, DressingCamera.Region.TORSO],
		[&"shoes", SHOES, DressingCamera.Region.FEET]]
	for size in [Vector2i(360, 640), Vector2i(360, 800), Vector2i(400, 640), Vector2i(360, 780)]:
		for c in cases:
			var server := FakeServer.new()
			server.prices[c[1]] = 80
			var room: Node = await _room(server, size)
			room.parts_panel._show_slot(c[0])
			room._on_slot_changed(c[0])
			await get_tree().create_timer(0.5).timeout   # the push-in (0.35)
			var plain_z: float = room.cam.position.z
			var plain_eye: float = room.cam.position.y + room.cam.v_offset
			await _try_on(room, c[0], c[1])
			await get_tree().create_timer(0.5).timeout
			var what := "%s %s" % [size, c[0]]
			assert_str(room.bar_part).override_failure_message(what).is_equal(c[1])
			assert_int(room.cam.focus_region).override_failure_message(what).is_equal(c[2])
			var top_bar := room.get_node("UI/SafeArea/VBox/TopBar") as Control
			var top: float = top_bar.get_global_rect().end.y
			var bar_top: float = room.buy_bar.get_global_rect().position.y
			var box := DressingCamera.region_box(c[2])
			for i in 8:
				var p: Vector2 = room.cam.unproject_position(box.get_endpoint(i))
				assert_float(p.y).override_failure_message("%s: corner %d at %.1f, the top bar to %.1f" % [what, i, p.y, top]) \
					.is_greater_equal(top + DressingCamera.BAR_FIT_MARGIN - 0.5)
				assert_float(p.y).override_failure_message("%s: corner %d at %.1f, the bar from %.1f" % [what, i, p.y, bar_top]) \
					.is_less_equal(bar_top - DressingCamera.BAR_FIT_MARGIN + 0.5)
				assert_float(p.x).override_failure_message("%s: corner %d at x %.1f" % [what, i, p.x]).is_between(0.0, float(size.x))
			# the part is still close: nearer than the whole figure's framing over the bar
			var full_z: float = room.cam.position.z
			room.cam.focus_region = DressingCamera.Region.FULL
			room.cam.reframe(room.rig, Vector2(size))
			assert_float(full_z).override_failure_message(what).is_less(room.cam.position.z)
			room.cam.focus_region = c[2]
			# the bar gone (the slot's default put back): the plain close framing again
			room.parts_panel._select_part(c[0], String(Avatar.slot_table.default_config().slots.get(c[0], "")))
			await _idle(room)
			await get_tree().create_timer(0.5).timeout
			assert_str(room.bar_part).override_failure_message(what).is_equal("")
			assert_float(room.cam.position.z).override_failure_message(what).is_equal_approx(plain_z, 0.0001)
			assert_float(room.cam.position.y + room.cam.v_offset).override_failure_message(what).is_equal_approx(plain_eye, 0.0001)

## SEN-C-634 (C-615#54, attachment-6380: Outfit 1's white shorts cut by the buy bar on 1080x2400): with the bar up, the
## top framing shows the whole outfit tried on, every corner of its box down to the hem between the top bar's foot and
## the bar's top, BAR_FIT_MARGIN clear. An outfit ending above the torso box (Outfit 73, the qipao) keeps SEN-C-615's
## framing; trying one outfit after another with the bar up follows each hem.
func test_top_framing_holds_the_whole_outfit_tried_on_between_the_bars() -> void:
	var cloths: Array = PartsPanel.pack_parts(&"cloth")
	var shorts: String = cloths[0].id    # Outfit 1, shirt and shorts
	var qipao: String = cloths[72].id    # Outfit 73
	var trousers := "cloth4"             # to the ankle
	assert_str(PartsPanel.part_label(&"cloth", shorts)).is_equal("Outfit 1")
	assert_str(PartsPanel.part_label(&"cloth", qipao)).is_equal("Outfit 73")
	var torso := DressingCamera.region_box(DressingCamera.Region.TORSO)
	for size in [Vector2i(360, 800), Vector2i(360, 640)]:
		var server := FakeServer.new()
		for p in [shorts, qipao, trousers]: server.prices[p] = 80
		var room: Node = await _room(server, size)
		room.parts_panel._show_slot(&"cloth")
		room._on_slot_changed(&"cloth")
		await get_tree().create_timer(0.5).timeout
		var top_bar := room.get_node("UI/SafeArea/VBox/TopBar") as Control
		var top: float = top_bar.get_global_rect().end.y
		# one after another, the bar staying up: the camera follows each hem
		for part in [qipao, shorts, trousers, qipao]:
			room.parts_panel._select_part(&"cloth", part)
			await _idle(room)
			await get_tree().create_timer(0.5).timeout
			var what := "%s %s" % [size, part]
			assert_str(room.bar_part).override_failure_message(what).is_equal(part)
			assert_str(room.rig.worn_part(&"cloth").id).override_failure_message(what).is_equal(part)
			var hem: float = DressingCamera.outfit_floor_of(room.rig, &"cloth", part)
			assert_float(room.cam.outfit_floor).override_failure_message(what).is_equal_approx(hem, 0.0001)
			var bar_top: float = room.buy_bar.get_global_rect().position.y
			var box := DressingCamera.outfit_box(hem)
			for i in 8:
				var p: Vector2 = room.cam.unproject_position(box.get_endpoint(i))
				assert_float(p.y).override_failure_message("%s: corner %d at %.1f, the top bar to %.1f" % [what, i, p.y, top]) \
					.is_greater_equal(top + DressingCamera.BAR_FIT_MARGIN - 0.5)
				assert_float(p.y).override_failure_message("%s: corner %d at %.1f, the bar from %.1f" % [what, i, p.y, bar_top]) \
					.is_less_equal(bar_top - DressingCamera.BAR_FIT_MARGIN + 0.5)
			var z: float = room.cam.position.z
			var eye: float = room.cam.position.y + room.cam.v_offset
			# SEN-C-615's framing, the top's box alone
			room.cam.outfit_floor = INF
			room.cam.reframe(room.rig, Vector2(size))
			if part == qipao:
				assert_float(hem).override_failure_message(what).is_greater_equal(torso.position.y)
				assert_float(z).override_failure_message(what).is_equal_approx(room.cam.position.z, 0.0001)
				assert_float(eye).override_failure_message(what).is_equal_approx(room.cam.position.y + room.cam.v_offset, 0.0001)
			else:
				assert_float(hem).override_failure_message(what).is_less(torso.position.y)
				assert_float(z).override_failure_message(what).is_greater(room.cam.position.z)
			room.cam.outfit_floor = hem
			room.cam.reframe(room.rig, Vector2(size))
		# the bar gone (the default outfit back): the plain close framing, no hem
		room.parts_panel._select_part(&"cloth", String(Avatar.slot_table.default_config().slots.get(&"cloth", "")))
		await _idle(room)
		await get_tree().create_timer(0.5).timeout
		assert_str(room.bar_part).is_equal("")
		assert_float(room.cam.outfit_floor).is_equal(INF)
