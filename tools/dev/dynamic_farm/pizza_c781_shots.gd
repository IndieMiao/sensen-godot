extends SceneTree
## SEN-C-781 review pictures on a desktop (not device evidence): the pizza shift (pizza_shift.tscn) on a stand-in for the
## server's pizza commands, at pizza level 19 (the second batch's new ingredients on placeholders). The recipe book with
## its shop looks; the bench's two tabs; the cheese crust taken up the first time (its gesture shown, the dashed ring) and
## drawn round the rim; bacon strips drawn; the step after the oven with only its trays, basil in its first uses (a
## circle a slice) and parmesan scattered; a pretend settlement and the shift's summary with a level up and a new shop
## look; the pizzeria with the looks' placeholders. Nothing is graded here: the settlement is the stand-in's. Run in a
## window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --rendering-driver opengl3 --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/pizza_c781_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const ROOM := "res://scenes/dynamic_farm/parcel_pizzeria.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const HALF := {"sauce": "tomato", "cheese": true, "toppings": {"bacon": "normal", "onion": "normal"}, "season": [],
	"after": {"balsamic": "normal"}}
const ORDER := {"look_seed": 3119, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false,
	"halves": {"L": HALF, "R": HALF}, "slices": 6, "kind": "named", "recipe": "sunset", "name": "Sunset", "special": "corn",
	"difficulty": 4, "patience_ms": 131000, "oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": []}}
var out := ""
var ms := 1000000

## Opening the shop and the customer's moment are answered; nothing is graded.
class StandIn extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	func _init(test: Object) -> void:
		t = test
		var known := {}
		var rules := preload("res://modules/dynamic_farm/pizza_shop.gd").rules()
		for id in rules.recipes:
			var rec: Dictionary = rules.recipes[id]
			if rec.get("hidden") != true and int(rec.level) <= 11 or id in ["hawaiian", "carbonara", "green_goddess",
					"cheesy_edge", "sunset"]:
				known[id] = {"learned": true, "made": 2, "best": "great"}
		known.critics_fire = {"asked": 1, "tries": [{"items": ["bacon", "corn", "pepper"], "right": 2}]}
		var uses := {"tomato": 40, "cream": 20, "cheese": 40}
		for id in ["pepperoni", "mushroom", "corn", "pepper", "chili", "onion", "pineapple", "herbs", "olive", "tomato_slice", "basil", "bacon"]:
			uses[id] = 9
		uses.basil = 1
		farm = {"v": 1, "level": 6, "coins": 900, "bag": {}, "energy": {"value": 150, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 300, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 60, "shift": null, "last_shift": null, "level": 19, "xp": 2500, "recipes": known,
				"uses": uses}}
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
					p.shifts = 61
					p.shift = {"id": 61, "opened_at": int(t.ms), "size": 6, "results": [], "level": 19, "xp": 0, "mystery": 0}
					p.seq = 501
					var o: Dictionary = ORDER.duplicate(true)
					o.id = 501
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
	print("C781_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

func _draw(page: Control, points: Array) -> void:
	page.bench_press(_at(page, points[0].x, points[0].y))
	for q: Vector2 in points: page.bench_drag(_at(page, q.x, q.y))
	page.bench_release(_at(page, points[-1].x, points[-1].y))

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var stand := StandIn.new(self)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": stand, "parcel_id": "p-c781-shots"})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	page.open_book()
	await _wait(0.8)
	var scroll: ScrollContainer = page.find_child("Scroll", true, false)
	var looks: Control = page.find_child("LooksTitle", true, false)
	if scroll != null and looks != null: scroll.scroll_vertical = int(looks.position.y) - 20
	await _wait(0.3)
	await _shot("01_recipe_book_shop_looks")
	page.close_modal()
	page._show_counter_empty()
	await _wait(0.3)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	while not page.talk.is_last():
		ms += 1500
		page.talk.tap()
		await process_frame
	await _wait(0.3)
	await _shot("02_named_sunset")
	await page._take_order()
	await _wait(0.6)
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))
	await _wait(0.4)
	page.pick_tool("crust", "cheese_crust")
	await _wait(0.5)
	await _shot("03_base_tab_crust_first_time_gesture")
	var ring: Array = []
	for k in 36: ring.append(Vector2.from_angle(deg_to_rad(90.0 + k * 10.0)) * 0.95)
	_draw(page, ring)
	page.pick_tool("sauce", "tomato")
	var y := -0.8
	while y <= 0.81:
		_draw(page, [Vector2(-0.85, y), Vector2(-0.3, y), Vector2(0.3, y), Vector2(0.85, y)])
		y += 0.2
	page.pick_tool("cheese", "mozzarella")
	y = -0.8
	while y <= 0.81:
		_draw(page, [Vector2(-0.85, y), Vector2(-0.3, y), Vector2(0.3, y), Vector2(0.85, y)])
		y += 0.16
	page._tabs.get_child(1).pressed.emit()
	await _wait(0.3)
	page.pick_tool("topping", "bacon")
	for sy in [0.35, -0.35]:
		for x0 in [-0.85, 0.15]:
			var strip: Array = []
			for k in 9: strip.append(Vector2(x0 + 0.09 * k, sy))
			_draw(page, strip)
	page.pick_tool("topping", "onion")
	for a in [100, 150, 200, 250, 290, 340, 30, 70]:
		page.bench_press(_at(page, cos(deg_to_rad(a)) * 0.55, sin(deg_to_rad(a)) * 0.55))
		page.bench_release(_at(page, cos(deg_to_rad(a)) * 0.55, sin(deg_to_rad(a)) * 0.55))
	await _wait(0.4)
	await _shot("04_toppings_tab_bacon_strips_crust")
	page._tool_pressed("bake")
	await _wait(0.4)
	page.push_in()
	await _wait(0.4)
	ms += 9000
	await _wait(0.2)
	page.pull_out()
	await _wait(1.2)
	page.pick_tool("after", "basil")
	await _wait(0.5)
	await _shot("05_after_the_oven_basil_first_uses")
	page.pick_tool("after", "balsamic")
	for a in [60.0, 90.0, 120.0]:
		var d := Vector2.from_angle(deg_to_rad(a))
		_draw(page, [d * -0.7, d * -0.35, Vector2.ZERO, d * 0.35, d * 0.7])
	page.pick_tool("after", "parmesan")
	var path: Array = []
	for k in 25: path.append(Vector2(-0.6 + 0.05 * k, 0.15 if k % 8 < 4 else -0.15))
	_draw(page, path)
	page.tool = {}
	page._refresh_top()
	await _wait(0.5)
	await _shot("06_balsamic_zigzags_parmesan_scattered")
	page.verdict_s = 60.0
	page.result_hold_s = 60.0
	page.step = "result"
	page.show_result({"order_id": 501, "tier": "great", "parts": {"toppings": 0.86, "sauce": 1.0, "cheese": 1.0, "bake": 1.0, "slices": 1.0,
		"box": 1.0}, "coins": 34, "tip": 2, "mood": "happy", "xp": 5.0, "wrong": [["parmesan", "count"]]}, "Sunset")
	await _wait(0.4)
	page.show_result_card()
	await _wait(0.8)
	await _shot("07_result_wrong_amount")
	page.close_modal()
	stand.farm.pizza.level = 20
	stand.farm.pizza.recipes.harbor_lights = {"learned": true}
	stand.farm.pizza.recipes.white_pie = {"learned": true}
	page.farm = stand.farm.duplicate(true)
	page.show_summary({"id": 61, "opened_at": ms, "closed_at": ms + 600000, "end": "done", "size": 6, "coins": 160, "tip": 9,
		"results": [{"no": 1, "order_id": 501, "result": "served", "tier": "great", "coins": 36, "tip": 2},
			{"no": 2, "order_id": 502, "result": "served", "tier": "perfect", "coins": 40, "tip": 4},
			{"no": 3, "order_id": 503, "result": "served", "tier": "great", "coins": 22, "tip": 1},
			{"no": 4, "order_id": 504, "result": "dropped"},
			{"no": 5, "order_id": 505, "result": "served", "tier": "great", "coins": 30, "tip": 2},
			{"no": 6, "order_id": 506, "result": "served", "tier": "okay", "coins": 32, "tip": 0}],
		"xp": 41, "level_from": 19, "level": 20, "learned": ["harbor_lights", "white_pie"]})
	await _wait(0.8)
	await _shot("08_summary_level_20_truffle_new_look")
	page.queue_free()
	await _wait(0.3)
	var store := LocalStore.new("p-c781-room", out.path_join("save"))
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": 0,
		"level": 6}), 1)
	var room: Node3D = (load(ROOM) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": "p-c781-room"})
	root.add_child(room)
	await _wait(2.0)
	room.place_looks(["neon_sign", "patio", "stone_oven", "menu_board", "critic_award"])
	await _wait(0.6)
	await _shot("09_pizzeria_all_shop_looks_placeholders")
	print("C781_DONE")
	quit()
