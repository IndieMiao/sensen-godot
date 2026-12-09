extends SceneTree
## SEN-C-506 review pictures on a desktop (not device evidence): the pizza bench (pizza_shift.tscn) on a stand-in for the
## server's pizza commands. A veteran's order (the most trays, two rows): a tray of the lower row tapped, its ingredient
## lifted out of its well (the rows' rects and the lifted ingredient's top printed); then a quick pizza through the oven
## and the cutting board to the open box, carried up over the box's top (the slices card out of its way). Run in a
## window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 720x1600x24" godot --path <project> --rendering-driver opengl3 --resolution 720x1600 \
##     --script res://tools/dev/dynamic_farm/pizza_c506_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const MOST_TRAYS := {"look_seed": 2919301147, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "cream", "cheese": true, "toppings": {"pepperoni": "normal", "mushroom": "normal", "corn": "normal"},
		"season": ["chili", "herbs"]}, "R": {"sauce": "tomato", "cheese": true, "toppings": {"pepper": "normal", "onion": "normal",
		"olive": "normal"}, "season": []}}, "bake": 2, "slices": 8, "special": "corn", "difficulty": 11}
var out := ""
## The page's clock (ms), moved on by hand past the oven's shortest time.
var ms := 1000000

## Opening the shop and the customer starting to order are answered; nothing is graded.
class StandIn extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	func _init(test: Object) -> void:
		t = test
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 100, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 50, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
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
					if p.shift != null: return _reply(false, "SHIFT_OPEN")
					farm.energy.value = int(farm.energy.value) - 40
					p.shifts = 1
					p.shift = {"id": 1, "opened_at": int(t.ms), "size": 5, "results": []}
					p.seq = 1
					var o: Dictionary = MOST_TRAYS.duplicate(true)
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
	print("C506_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": StandIn.new(self), "parcel_id": "p-c506-shots"})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	# SEN-C-637: the customer's lines tapped through to the last (Okay! comes with it).
	while not page.talk.is_last():
		page.talk.tap()
		await process_frame
	await page._take_order()
	await _wait(0.6)
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))
	await _wait(0.4)
	# Two rows: a tray of the lower row picked, its ingredient lifted out of its well.
	var trays: Array = page._trays.get_children()
	var upper_bottom := -INF
	var lower_top := INF
	for tray: Control in trays:
		var r: Rect2 = tray.get_global_rect()
		if r.position.y < trays[0].get_global_rect().position.y + 1.0: upper_bottom = maxf(upper_bottom, r.end.y)
		else: lower_top = minf(lower_top, r.position.y)
	var lower: Control = trays[-1]
	lower.picked.emit()
	await _wait(0.5)
	var top: float = lower.get_global_rect().position.y + lower.held_top()
	print("C506_TRAYS n=%d well=%.1f upper_row_bottom=%.1f lower_row_top=%.1f lifted_top=%.1f picked=%s" % [trays.size(),
		lower.well, upper_bottom, lower_top, top, lower.picked_now])
	await _shot("01_two_rows_lower_tray_lifted")
	# A quick pizza through the oven and the cutting board to the open box.
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.5, 0.0))
	page.bench_drag(_at(page, 0.5, 0.0))
	page.bench_release(_at(page, 0.5, 0.0))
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
	for deg in [90, 45, 0, 135]:
		var d := Vector2.from_angle(deg_to_rad(deg))
		page.bench_press(_at(page, -d.x * 1.3, -d.y * 1.3))
		for k in range(1, 6):
			var p := (-d * 1.3).lerp(d * 1.3, k / 6.0)
			page.bench_drag(_at(page, p.x, p.y))
		page.bench_release(_at(page, d.x * 1.3, d.y * 1.3))
	page._tool_pressed("box_it")
	await _wait(0.6)
	await _shot("02_box_open_pizza_waiting")
	# Carried up over the box's top, where the slices card stands.
	var from := _at(page, 0.0, 0.0)
	page.bench_press(from)
	var card: Control = page.box_card
	var to := Vector2(from.x, card.get_global_rect().get_center().y)
	for k in range(1, 9): page.bench_drag(from.lerp(to, k / 8.0))
	await _wait(0.2)
	print("C506_BOX carry=%s card_visible=%s pizza_center=%s card_rect=%s" % [page._carry, card.visible, page._dough.get_global_transform_with_canvas().origin,
		card.get_global_rect()])
	await _shot("03_pizza_carried_over_box_top")
	page.bench_release(from)
	await _wait(0.6)
	print("C506_BOX_BACK carry=%s card_visible=%s" % [page._carry, card.visible])
	await _shot("04_pizza_back_card_back")
	quit()
