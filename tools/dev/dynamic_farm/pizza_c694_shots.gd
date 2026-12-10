extends SceneTree
## SEN-C-694 review pictures on a desktop (not device evidence): the pizza shift (pizza_shift.tscn) on a stand-in for the
## server's pizza commands. The customer's words at the counter (the first line, then the last with the keys) right
## under their face; the bench with the dough in its bowl and no bin or Undo key; the pepperoni tapped up out of its tray
## (lifted, no frame round the well); the cutting board after the cuts (Box it up ready: no ring or glow); the box open
## with its slices card on the paper and wood edge; packed, a pretend verdict at the counter, then the result card with
## the words above it. Prints the face, the words' card and the step dots' rects. Run in a
## window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --rendering-driver opengl3 --resolution 360x640 \
##     --script res://tools/dev/dynamic_farm/pizza_c694_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const ORDER := {"look_seed": 1171, "personality": "easygoing", "critic": false, "vague": false, "asked": false, "split": false,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []}}, "slices": 6,
	"special": "corn", "difficulty": 2, "oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": []}}
var out := ""
var ms := 1000000

## Opening the shop and the customer's moment are answered; nothing is graded.
class StandIn extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	func _init(test: Object) -> void:
		t = test
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 100, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 0, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 0, "shift": null, "last_shift": null}}
	func _reply(ok: bool, code := "") -> Dictionary:
		return {"ok": ok, "code": code, "index": 0, "farm": farm.duplicate(true), "farm_version": version, "server_time": int(t.ms)}
	func read() -> Dictionary: return _reply(true)
	func send(base: int, commands: Array) -> Dictionary:
		if base != version: return _reply(false, "VERSION_CONFLICT")
		var p: Dictionary = farm.pizza
		for c: Dictionary in commands:
			match str(c.type):
				"pizza_talk":
					if p.order != null and not p.order.has("talk_ms"): p.order.talk_ms = int(c.at_ms)
				"pizza_open":
					farm.energy.value = int(farm.energy.value) - 40
					p.shifts = 1
					p.shift = {"id": 1, "opened_at": int(t.ms), "size": 5, "results": []}
					p.seq = 1
					var o: Dictionary = ORDER.duplicate(true)
					o.id = 1
					o.no = 1
					o.at = int(t.ms)
					p.order = o
				_: return _reply(false, "NOT_HERE")
		version += 1
		return _reply(true)

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var path := out.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("C694_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

func _talk_rects(page: Control, label: String) -> void:
	print("C694_TALK %s view=%s head=%s chin=%s words=%s dots=%s" % [label, page.size, page._station_point(page.HEAD),
		page._station_point(page.CHIN), page.talk.get_global_rect(), page.steps_view.get_global_rect()])

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": StandIn.new(self), "parcel_id": "p-c694-shots"})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	await _wait(0.6)
	_talk_rects(page, "first")
	await _shot("01_counter_first_line")
	while not page.talk.is_last():
		ms += 1500
		page.talk.tap()
		await process_frame
	await _wait(0.4)
	_talk_rects(page, "last")
	await _shot("02_counter_last_line_keys")
	await page._take_order()
	await _wait(0.6)
	print("C694_BENCH bin=%s undo=%s" % [page.find_child("Bin", true, false), page.find_child("Undo", true, false)])
	await _shot("03_bench_no_bin_no_undo")
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))
	await _wait(0.4)
	page.pick_tool("sauce", "tomato")
	var y := -0.8
	while y <= 0.81:
		page.bench_press(_at(page, -0.85, y))
		for k in range(1, 9): page.bench_drag(_at(page, -0.85 + 1.7 * k / 8.0, y))
		page.bench_release(_at(page, 0.85, y))
		y += 0.2
	for tray: Control in page._trays.get_children():
		if tray.id == "pepperoni": tray.picked.emit()
	await _wait(0.5)
	for k in 3:
		page.bench_press(_at(page, -0.4 + 0.4 * k, -0.2))
		page.bench_release(_at(page, -0.4 + 0.4 * k, -0.2))
	await _wait(0.3)
	print("C694_PICKED tool=%s" % [page.tool])
	await _shot("04_pepperoni_picked_up")
	page._tray_tapped({"kind": "topping", "id": "pepperoni"})
	page._tool_pressed("bake")
	await _wait(0.4)
	page.push_in()
	await _wait(0.4)
	ms += 9000
	await _wait(0.3)
	page.pull_out()
	await _wait(1.0)
	page._tool_pressed("slice")
	await _wait(0.4)
	for deg in [90, 30, 150]:
		var d := Vector2.from_angle(deg_to_rad(deg))
		page.bench_press(_at(page, -d.x * 1.3, -d.y * 1.3))
		for k in range(1, 6):
			var p := (-d * 1.3).lerp(d * 1.3, k / 6.0)
			page.bench_drag(_at(page, p.x, p.y))
		page.bench_release(_at(page, d.x * 1.3, d.y * 1.3))
	await _wait(0.6)
	await _shot("05_cut_board_box_it_ready")
	page._tool_pressed("box_it")
	await _wait(0.8)
	await _shot("06_box_open_slices_card")
	# Packed and on to the counter; a pretend settlement there (nothing graded): the verdict under the face, then the
	# result card (a bottom sheet) and the words above it.
	var from := _at(page, 0.0, 0.0)
	var into: Vector2 = page._dough.get_parent().get_global_transform_with_canvas().origin
	page.bench_press(from)
	for k in range(1, 9): page.bench_drag(from.lerp(into, k / 8.0))
	page.bench_release(into)
	await _wait(2.5)
	page.verdict_s = 60.0
	page.result_hold_s = 60.0
	page.show_result({"order_id": 1, "tier": "great", "parts": {"toppings": 1.0, "sauce": 1.0, "cheese": 1.0, "bake": 0.7,
		"slices": 1.0, "box": 1.0}, "coins": 18, "tip": 2, "mood": "happy"}, "Pepperoni")
	await _wait(0.6)
	_talk_rects(page, "verdict station=%s" % page._station_name)
	await _shot("07_counter_verdict")
	page.show_result_card()
	await _wait(0.8)
	_talk_rects(page, "over_sheet sheet_top=%.0f visible=%s" % [float(page._modal.get_meta("sheet_top", -1.0)) if page._modal != null else -1.0,
		page.talk.visible])
	await _shot("08_counter_result_card_words_above")
	print("C694_DONE")
	quit()
