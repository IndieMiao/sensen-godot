extends SceneTree
## SEN-C-819 review picture on a desktop (not device evidence): the same pizza baked right, one bake over and burnt, side
## by side: tomato, a pepperoni, a pinch of herbs and a bacon strip in the oven, then basil, the burrata and a balsamic
## zigzag after it; the oven's sectors browned to match. Run before and after the change to compare. Run in a window
## (headless draws nothing), e.g.
##   godot --path <project> --resolution 960x340 --script res://tools/dev/dynamic_farm/pizza_c819_shots.gd -- <new png>
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
const DOUGH := "res://scenes/dynamic_farm/pizza_dough.gd"
## Each look and its sectors' doneness (pizza_dough.gd sector_color: 100 right, past 125 dark).
const LOOKS := [["right", 100.0], ["over", 125.0], ["burnt", 150.0]]

func _initialize() -> void:
	_run.call_deferred()

func _work(rules: Dictionary) -> RefCounted:
	var work := Work.new(rules.sauces.size())
	work.dough = Work.FLAT
	work.rolled = 1.0
	work.begin_stroke("sauce", 1)
	for y in [-0.6, -0.3, 0.0, 0.3, 0.6]:
		for x in [-0.7, 0.7]: work.add_point(x, y)
	work.end_stroke()
	work.begin_stroke("cheese")
	for y in [-0.5, 0.0, 0.5]:
		for x in [-0.6, 0.6]: work.add_point(x, y)
	work.end_stroke()
	for p in [[0.35, 0.45], [-0.4, -0.45], [0.5, -0.1]]: work.place("pepperoni", p[0], p[1], 15.0)
	work.place("herbs", -0.5, 0.2, 0.0, "season")
	work.begin_line("bacon", -0.6, -0.15)
	for k in 6: work.add_line_point(-0.6 + 0.12 * (k + 1), -0.15)
	work.end_line()
	for p in [[0.1, 0.6], [-0.2, 0.35], [0.3, -0.5], [-0.6, -0.1]]: work.place("basil", p[0], p[1], 0.0, "after")
	work.place("burrata", 0.0, 0.0, 0.0, "after")
	work.begin_line("balsamic", -0.55, 0.55)
	for k in 8: work.add_line_point(-0.55 + 0.14 * (k + 1), 0.55 - 0.14 * (k + 1) + (0.08 if k % 2 == 0 else -0.08))
	work.end_line()
	return work

func _run() -> void:
	var out: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "user://c819.png"
	root.size = Vector2i(960, 340)
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_factor = 1.0
	var bg := ColorRect.new()
	bg.color = Color("3A2A1E")
	bg.size = Vector2(960, 340)
	root.add_child(bg)
	var rules := Shop.rules()
	for k in LOOKS.size():
		var dough: Node2D = load(DOUGH).new(rules.sauces.size())
		dough.radius = 130.0
		if "after_ids" in dough: dough.after_ids = rules.after
		dough.position = Vector2(160 + 320 * k, 160)
		root.add_child(dough)
		dough.show_work(_work(rules))
		dough.bake_look(LOOKS[k][0])
		var sectors: Array = []
		for s in 8: sectors.append(LOOKS[k][1])
		dough.set_sectors(sectors)
		var label := Label.new()
		label.text = LOOKS[k][0]
		label.add_theme_color_override("font_color", Color.WHITE)
		label.position = Vector2(140 + 320 * k, 300)
		root.add_child(label)
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	print("C819_SHOT %s %s" % [out, image.save_png(out)])
	quit()
