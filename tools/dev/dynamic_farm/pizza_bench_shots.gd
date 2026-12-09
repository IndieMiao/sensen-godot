extends SceneTree
## SEN-C-481 review pictures on a desktop (not device evidence): the pizza bench (pizza_shift.tscn) on a stand-in for the
## server's pizza commands, driven through the page's own bench input — the bare board with the dough in its bowl and the
## bin; the ball dragged out and on the board; rolled out part way and flat; sauce in hand (lifted out of its tray) and one
## stroke across; strokes across, down and round on three pizzas (each binned before the next); a whole half and half
## pizza (both halves as bright, the divider only); the pizza held over the bin; the new ball after it; cream stroked
## round over tomato. The stand-in never
## grades anything. Run in a window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 720x1600x24" godot --path <project> --rendering-driver opengl3 --resolution 720x1600 \
##     --script res://tools/dev/dynamic_farm/pizza_bench_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const ORDER := {"look_seed": 2919301147, "personality": "easygoing", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": false, "toppings": {"mushroom": "few"}, "season": []}}, "slices": 6, "special": "corn",
	"difficulty": 4, "name": "Pepperoni / Cheeseless Mushroom"}
var out := ""

## Only opening the shop is answered: the first customer of a shift waits at the counter.
class StandIn extends RefCounted:
	var farm := {}
	var version := 1
	func _init() -> void:
		farm = {"v": 1, "level": 2, "coins": 100, "bag": {}, "energy": {"value": 100, "at": _now(), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 0, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 0, "shift": null, "last_shift": null}}
	func _now() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
	func _reply(ok: bool, code := "") -> Dictionary:
		return {"ok": ok, "code": code, "index": 0, "farm": farm.duplicate(true), "farm_version": version, "server_time": _now()}
	func read() -> Dictionary: return _reply(true)
	func send(base: int, commands: Array) -> Dictionary:
		if base != version: return _reply(false, "VERSION_CONFLICT")
		var p: Dictionary = farm.pizza
		# SEN-C-504: when the customer started ordering, kept on the order.
		if commands.size() == 1 and str(commands[0].type) == "pizza_talk" and p.order != null:
			if not p.order.has("talk_ms"): p.order.talk_ms = int(commands[0].at_ms)
			version += 1
			return _reply(true)
		if str(commands[0].type) != "pizza_open" or p.shift != null: return _reply(false, "NOT_HERE")
		farm.energy.value = int(farm.energy.value) - 40
		p.shifts = 1
		p.shift = {"id": 1, "opened_at": _now(), "size": 5, "results": []}
		p.seq = 1
		var o: Dictionary = ORDER.duplicate(true)
		o.id = 1
		o.no = 1
		o.at = _now()
		p.order = o
		version += 1
		return _reply(true)

func _initialize() -> void:
	_run.call_deferred()

func _shot(name: String) -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	var path := out.path_join(name + ".png")
	root.get_texture().get_image().save_png(path)
	print("PIZZA_BENCH_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

## A stroke through the dough points `pts` (dough radii), with the picked sauce or cheese.
func _stroke(page: Control, pts: Array) -> void:
	page.bench_press(_at(page, pts[0].x, pts[0].y))
	for p: Vector2 in pts.slice(1): page.bench_drag(_at(page, p.x, p.y))
	page.bench_release(_at(page, pts[-1].x, pts[-1].y))

func _line(from: Vector2, to: Vector2, n := 16) -> Array:
	return range(n + 1).map(func(k): return from.lerp(to, k / float(n)))

func _rub(page: Control, swipes: int) -> void:
	page.bench_press(_at(page, -0.4, 0.0))
	for k in swipes: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))

func _ready_dough(page: Control) -> void:
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	_rub(page, 8)

## The pizza dragged into the bin (nothing in hand).
func _bin(page: Control) -> void:
	var keep: Dictionary = page.tool
	page.tool = {}
	page.bench_press(_at(page, 0.2, -0.2))
	page.bench_drag(_at(page, 0.2, -0.2) + Vector2(0, 20))
	page.bench_drag(page.bin.center())
	page.bench_release(page.bin.center())
	await _wait(0.4)
	page.pick_tool(str(keep.get("kind", "sauce")), str(keep.get("id", "tomato")))

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": StandIn.new(), "parcel_id": "p-bench-shots"})
	page.snapshot_dir = out.path_join("snapshots")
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
	await _shot("01_bench_ball_in_bowl")
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.55))
	await _shot("02_ball_dragged_out")
	page.drop_dough(_at(page, 0.0, 0.0))
	await _wait(0.4)
	await _shot("03_ball_on_board")
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 3: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.0))
	await _shot("04_rolled_part_way")
	_rub(page, 6)
	await _wait(0.4)
	await _shot("05_rolled_out")
	page.pick_tool("sauce", "tomato")
	await _wait(0.3)
	_stroke(page, _line(Vector2(-0.85, 0.25), Vector2(0.85, 0.25)))
	await _shot("06_sauce_in_hand_one_stroke_across")
	# Across, down and round, each on its own pizza.
	await _bin(page)
	_ready_dough(page)
	for row in [-0.45, -0.15, 0.15, 0.45]: _stroke(page, _line(Vector2(-0.85, row), Vector2(0.85, row)))
	await _shot("07_strokes_across")
	await _bin(page)
	_ready_dough(page)
	for x in [-0.45, -0.15, 0.15, 0.45]: _stroke(page, _line(Vector2(x, -0.85), Vector2(x, 0.85)))
	await _shot("08_strokes_down")
	await _bin(page)
	_ready_dough(page)
	for r in [0.25, 0.5, 0.75]: _stroke(page, range(49).map(func(k): return Vector2.from_angle(k * TAU / 48.0) * r))
	await _shot("09_strokes_round")
	# A whole half and half pizza: sauce over it all, cheese and pepperoni on one half, mushrooms on the other.
	await _bin(page)
	_ready_dough(page)
	var y := -0.85
	while y <= 0.86:
		_stroke(page, _line(Vector2(-0.9, y), Vector2(0.9, y), 18))
		y += 0.18
	page.pick_tool("cheese", "mozzarella")
	await _wait(0.3)
	for x in [-0.8, -0.6, -0.4, -0.2]: _stroke(page, _line(Vector2(x, -0.8), Vector2(x, 0.8)))
	page.pick_tool("topping", "pepperoni")
	for k in 5: page.bench_press(_at(page, -0.55 + 0.15 * (k % 2), -0.55 + 0.28 * k)); page.bench_release(_at(page, -0.55 + 0.15 * (k % 2), -0.55 + 0.28 * k))
	page.pick_tool("topping", "mushroom")
	await _wait(0.3)
	for k in 3: page.bench_press(_at(page, 0.5, -0.4 + 0.4 * k)); page.bench_release(_at(page, 0.5, -0.4 + 0.4 * k))
	await _shot("10_half_and_half_both_halves_alike")
	page.tool = {}
	page._refresh_top()
	page.bench_press(_at(page, 0.2, -0.2))
	page.bench_drag(_at(page, 0.2, -0.2) + Vector2(0, 20))
	page.bench_drag(page.bin.center() + Vector2(10, -16))
	await _shot("11_pizza_over_the_bin")
	page.bench_release(page.bin.center() + Vector2(10, -16))
	await _wait(0.5)
	await _shot("12_binned_new_ball")
	# The cream over the tomato where it went (a later stroke covers), each its own colour.
	_ready_dough(page)
	page.pick_tool("sauce", "tomato")
	for row in [-0.5, -0.2, 0.1, 0.4]: _stroke(page, _line(Vector2(-0.85, row), Vector2(0.85, row)))
	page.pick_tool("sauce", "cream")
	_stroke(page, range(49).map(func(k): return Vector2.from_angle(k * TAU / 48.0) * 0.45))
	await _shot("13_cream_round_over_tomato")
	page.queue_free()
	await process_frame
	quit()
