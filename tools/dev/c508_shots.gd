extends SceneTree
## SEN-C-508 review captures: the dressing room with its shop (SEN-C-502 scheme A, the owner's Q-816) against a local
## stand-in of the server's wardrobe (a scratch store, never the player's; nothing goes to a server):
##   xvfb-run godot --path . --rendering-driver opengl3 --script res://tools/dev/c508_shots.gd -- <out_dir>
## A-1 main (Bags › Sling), A-2 trying a part on sale (the bar), A-3 buy confirm, A-4 short of coins, A-5 bought,
## A-6 buy failed, A-7 Done with parts not bought, A-8 leaving with them, Owned on, the shop loading, the shop failing,
## Hair with parts on sale, Accessories › Headsets.


var out := ""

class Fake:
	var coins := 1533
	var bought := {}
	var version := 3
	var prices := {}
	var offline := false
	var slow := false

	func request(method: String, _path: String, body: Variant) -> Dictionary:
		var tree := Engine.get_main_loop() as SceneTree
		for i in (600 if slow else 2): await tree.process_frame
		if offline: return {"ok": false, "transport": false, "json": {}}
		if method == "GET": return {"ok": true, "json": {"bought": bought.duplicate(), "coins": coins,
			"shop": prices.keys().map(func(p): return {"part": p, "price": prices[p], "owned": bought.has(p)}), "farm_version": version}}
		var c := coins
		for cmd in body.commands:
			if cmd.type == "buy":
				if c < prices[cmd.item]: return {"ok": false, "json": {"code": "NOT_ENOUGH_COINS", "detail": {"coins": c, "need": prices[cmd.item]}}}
				c -= prices[cmd.item]
				bought[cmd.item] = 1
		coins = c
		version += 1
		return {"ok": true, "json": {"parcel": {"farm_version": version, "farm": {"coins": coins, "parts_bought": bought.duplicate()}}}}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c508_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name)

func _frames(n: int) -> void:
	for i in n: await process_frame

func _idle(room: Node) -> void:
	for i in 900:
		if not room.rig.is_busy(): break
		await process_frame
	await _frames(4)

## The parts on sale here: some of each new sub-category, a few effect parts among the backpacks.
func _prices() -> Dictionary:
	var p := {}
	var take := {&"hairHat": 3, &"backpack": 6, &"shoulderBag": 2, &"pocketBag": 2, &"glass": 3, &"mask": 3, &"headset": 3, &"messengerBag": 2}
	var avatar: Node = root.get_node("Avatar")
	var counts := {}
	for id in avatar.catalog.all_ids():
		var meta = avatar.catalog.part(id)
		if not meta.unreleased or not take.has(meta.slot): continue
		if int(counts.get(meta.slot, 0)) >= int(take[meta.slot]): continue
		counts[meta.slot] = int(counts.get(meta.slot, 0)) + 1
		p[meta.id] = 650 if meta.tier >= 1 else [90, 120, 180, 320][p.size() % 4]
	return p

func _room(fake: Fake) -> Node:
	var room: Node = load("res://scenes/dressing_room/dressing_room.tscn").instantiate()
	var shop: RefCounted = load("res://modules/avatar/wardrobe_shop.gd").new()
	shop.request = fake.request
	room.shop = shop
	root.add_child(room)
	await _idle(room)
	await _frames(60)
	return room

func _close(room: Node) -> void:
	room.queue_free()
	await _frames(4)

func _first_on_sale(room: Node, slot: StringName) -> String:
	for row in room.parts_panel.choices({slots = [slot]}):
		if room.shop.on_sale(row.id): return row.id
	return ""

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c508_shots_store"
	avatar.user_id = "c508"
	avatar.set_owned_parts([])
	avatar.save_outfit(avatar.slot_table.default_config())
	root.get_node("AppRouter")._navigation_pending = true   # Done and Discard stay in the room for the captures
	TranslationServer.set_locale("en")
	var fake := Fake.new()
	fake.prices = _prices()
	# The shop loading: the coins capsule's three dots.
	fake.slow = true
	var room: Node = await _room(fake)
	await _shot("c508_00_loading")
	await _close(room)
	fake.slow = false
	room = await _room(fake)
	room.parts_panel._show_slot(&"messengerBag", true)
	await _frames(90)
	await _shot("c508_A1_bags_sling")
	room.parts_panel._show_slot(&"backpack", true)
	await _frames(120)
	await _shot("c508_C_backpack_grid")
	var pack := _first_on_sale(room, &"backpack")
	room.parts_panel._select_part(&"backpack", pack)
	await _idle(room)
	await _frames(60)
	await _shot("c508_A2_trying_bar")
	room._ask_buy(pack)
	await _frames(40)
	await _shot("c508_A3_confirm")
	room._close_dialog()
	await _frames(20)
	# Short of coins.
	fake.coins = 583
	await room.shop.fetch()
	await _frames(40)
	room._ask_buy(pack)
	await _frames(12)
	await _shot("c508_A4_short")
	room._close_dialog()
	fake.coins = 1533
	await room.shop.fetch()
	await _frames(40)
	# The buy failing (no answer).
	room._ask_buy(pack)
	await _frames(20)
	fake.offline = true
	room.shop_dialog.primary.emit()
	await _frames(30)
	await _shot("c508_A6_failed")
	fake.offline = false
	room.shop_dialog.primary.emit()
	await _frames(20)
	await _shot("c508_A5_bought")
	await _frames(120)
	# Owned on.
	room.parts_panel.owned_toggle.button_pressed = true
	await _frames(30)
	await _shot("c508_owned_on")
	room.parts_panel.owned_toggle.button_pressed = false
	await _frames(10)
	# Hair with parts on sale, Accessories › Headsets trying one on.
	room.parts_panel._show_slot(&"hairHat", true)
	await _frames(120)
	await _shot("c508_C1_hair")
	room.parts_panel._show_slot(&"headset", true)
	await _frames(120)
	var headset := _first_on_sale(room, &"headset")
	room.parts_panel._select_part(&"headset", headset)
	await _idle(room)
	await _frames(60)
	await _shot("c508_C2_accessories_headsets")
	# Done with a part not bought (A-7), then leaving with it (A-8).
	var glass := _first_on_sale(room, &"glass")
	room.parts_panel._show_slot(&"glass", true)
	await _frames(30)
	room.parts_panel._select_part(&"glass", glass)
	await _idle(room)
	room._on_done()
	await _frames(60)
	await _shot("c508_A7_done_unbought")
	room._close_dialog()
	await _frames(30)
	room._on_back()
	await _frames(60)
	await _shot("c508_A8_leaving")
	await _close(room)
	# The shop failing to load.
	fake.offline = true
	room = await _room(fake)
	await _frames(30)
	await _shot("c508_load_failed")
	await _close(room)
	quit()
