extends SceneTree
## SEN-C-615 review captures: the dressing room's close framings with the buy bar up, and the slot tabs' band, against
## a local stand-in of the server's wardrobe (a scratch store, never the player's; nothing goes to a server):
##   xvfb-run -s "-screen 0 1280x1800x24" godot --path . --rendering-driver opengl3 --resolution 720x1560 \
##     --script res://tools/dev/c615_shots.gd -- <out_dir>
## For each of Hair (head), Outfits (top) and Shoes (feet): `before` is the plain close framing over the bar (as it was
## after SEN-C-554), `after` the exact fit between the top bar and the bar (SEN-C-615); `plain` the same tab with the
## bar away (unchanged). `band` crops the slot tabs' band.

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
	out = args[0] if args.size() > 0 else "user://c615_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

## `crop`: a part of the screen in UI units (the room's 360-wide view), scaled to the window's pixels.
func _shot(name: String, crop := Rect2(), view_w := 360.0) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if crop.has_area():
		var f := img.get_width() / view_w
		img = img.get_region(Rect2i(Vector2i(crop.position * f), Vector2i(crop.size * f)).intersection(Rect2i(Vector2i.ZERO, img.get_size())))
	img.save_png(out.path_join(name + ".png"))
	print("SHOT ", name, " ", img.get_size())

func _frames(n: int) -> void:
	for i in n: await process_frame

func _idle(room: Node) -> void:
	for i in 900:
		if not room.rig.is_busy(): break
		await process_frame
	await _frames(4)

## One part on sale per slot captured (the first of the pack's).
func _prices() -> Dictionary:
	var p := {}
	var avatar: Node = root.get_node("Avatar")
	for id in avatar.catalog.all_ids():
		var meta = avatar.catalog.part(id)
		if not meta.unreleased or not meta.slot in [&"hairHat", &"cloth", &"shoes"]: continue
		if p.values().has(meta.slot): continue
		p[meta.id] = meta.slot
	var prices := {}
	for id in p: prices[id] = 300
	return prices

func _run() -> void:
	var avatar: Node = root.get_node("Avatar")
	avatar.store.base_dir = "user://c615_shots_store"
	avatar.user_id = "c615"
	avatar.set_owned_parts([])
	avatar.save_outfit(avatar.slot_table.default_config())
	root.get_node("AppRouter")._navigation_pending = true
	TranslationServer.set_locale("en")
	var fake := Fake.new()
	fake.prices = _prices()
	var room: Node = load("res://scenes/dressing_room/dressing_room.tscn").instantiate()
	var shop: RefCounted = load("res://modules/avatar/wardrobe_shop.gd").new()
	shop.request = fake.request
	room.shop = shop
	root.add_child(room)
	await _idle(room)
	await _frames(60)
	for c in [[&"hairHat", "head"], [&"cloth", "top"], [&"shoes", "feet"]]:
		var slot: StringName = c[0]
		room.parts_panel._show_slot(slot, true)
		await _frames(60)
		await _shot("c615_%s_plain" % c[1])
		var part := ""
		for id in fake.prices:
			if avatar.catalog.part(id).slot == slot: part = id
		room.parts_panel._select_part(slot, part)
		await _idle(room)
		await _frames(60)
		await _shot("c615_%s_after" % c[1])
		room.cam.clear_of_bar = false
		room.cam.reframe(room.rig, room.get_viewport().get_visible_rect().size)
		await _frames(4)
		await _shot("c615_%s_before" % c[1])
		room.cam.clear_of_bar = true
		room.parts_panel._select_part(slot, String(avatar.slot_table.default_config().slots.get(slot, "")))
		await _idle(room)
		await _frames(30)
	var band: Rect2 = room.drawer.get_node("Band").get_global_rect()
	var view: Vector2 = room.get_viewport().get_visible_rect().size
	await _shot("c615_band", Rect2(0.0, band.position.y - 40.0, view.x, band.size.y + 80.0), view.x)
	room.queue_free()
	await _frames(4)
	quit()
