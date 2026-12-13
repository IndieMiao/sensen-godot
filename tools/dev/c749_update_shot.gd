extends SceneTree
## SEN-C-749 review capture: the whole-screen Update card (NetService.update_required) as a 426 update_required puts it up,
## drawn by the product code over a plain backdrop (a scripted transport; nothing goes to a server):
##   xvfb-run -s "-screen 0 1200x2500x24" godot --path . --rendering-driver opengl3 --resolution 1080x2400 \
##     --script res://tools/dev/c749_update_shot.gd -- <out_dir>
## Prints `CARD <title> keys=<texts> labels=<texts>`.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://c749_shot"
	DirAccess.make_dir_recursive_absolute(out)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.55, 0.7, 0.55)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.add_child(backdrop)
	root.add_child(layer)
	var net: Node = root.get_node("Net")
	net.use_transport(func(_m: String, _u: String, _h: PackedStringArray, _b: String) -> ApiClient.Response:
		return ApiClient.Response.new(true, 426, {"ok": false, "code": "update_required", "url": "https://example.test/app.apk"}),
		"https://shot.test/v1", "user://c749_shot_account.json")
	await net.client.request("GET", "/parcels/mine")
	for i in 40: await process_frame
	var card: CanvasLayer = net.update_card
	print("CARD %s keys=%s labels=%s" % [card.title_text(), card.find_children("*", "Button", true, false).map(func(b): return b.text),
		card.texts()])
	root.get_viewport().get_texture().get_image().save_png(out.path_join("c749_update_required.png"))
	quit(0)
