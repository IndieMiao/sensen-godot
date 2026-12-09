extends SceneTree
## SEN-C-634 review captures: the dressing room's top framing with an outfit on sale tried on under the buy bar, against
## a local stand-in of the server's wardrobe (a scratch store, never the player's; nothing goes to a server):
##   xvfb-run -s "-screen 0 1280x1800x24" godot --path . --rendering-driver opengl3 --resolution 720x1600 \
##     --script res://tools/dev/c634_shots.gd -- <out_dir>
## For Outfit 1 (shirt and shorts), Outfit 73 (the qipao) and cloth4 (trousers to the ankle): `after` is the framing down
## to the outfit's hem (SEN-C-634), `before` the torso box alone (as SEN-C-615 left it). `plain` is the Outfits tab with
## the bar away (unchanged).

var out := ""

class Fake:
	var coins := 1533
	var prices := {}

	func request(method: String, _path: String, _body: Variant) -> Dictionary:
		var tree := Engine.get_main_loop() as SceneTree
		for i in 2: await tree.process_frame
		if method == "GET": return {"ok": true, "json": {"bought": {}, "coins": coins,
			"shop": prices.keys().map(func(p): return {"part": p, "price": prices[p], "owned": false}), "farm_version": 3}}
		return {"ok": false, "json": {}}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c634_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func _frames(n: int) -> void:
	for i in n: await process_frame

func _idle(room: Node) -> void:
	for i in 900:
		if not room.rig.is_busy(): break
		await process_frame
	await _frames(4)

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c634_shots_store"
	avatar.user_id = "c634"
	avatar.set_owned_parts([])
	avatar.save_outfit(avatar.slot_table.default_config())
	root.get_node("AppRouter")._navigation_pending = true
	TranslationServer.set_locale("en")
	var panel_script: Script = load("res://scenes/dressing_room/parts_panel.gd")
	var cloths: Array = panel_script.pack_parts(&"cloth")
	var outfits := [[cloths[0].id, "outfit1"], [cloths[72].id, "outfit73"], ["cloth4", "trousers"]]
	var fake := Fake.new()
	for o in outfits: fake.prices[o[0]] = 300
	var room: Node = load("res://scenes/dressing_room/dressing_room.tscn").instantiate()
	var shop: RefCounted = load("res://modules/avatar/wardrobe_shop.gd").new()
	shop.request = fake.request
	room.shop = shop
	root.add_child(room)
	await _idle(room)
	await _frames(60)
	room.parts_panel._show_slot(&"cloth", true)
	await _frames(60)
	await _shot("c634_top_plain")
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	for o in outfits:
		room.parts_panel._select_part(&"cloth", o[0])
		await _idle(room)
		await _frames(60)
		var hem: float = room.cam.outfit_floor
		var bar_top: float = room.buy_bar.get_global_rect().position.y
		print("OUTFIT ", o[1], " ", o[0], " hem ", hem, " hem_row ", room.cam.unproject_position(Vector3(0, hem, 0)).y,
			" bar_top ", bar_top, " view ", view)
		await _shot("c634_%s_after" % o[1])
		room.cam.outfit_floor = INF
		room.cam.reframe(room.rig, view)
		await _frames(4)
		await _shot("c634_%s_before" % o[1])
		room.cam.outfit_floor = hem
		room.cam.reframe(room.rig, view)
	room.queue_free()
	await _frames(4)
	quit()
