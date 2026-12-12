extends SceneTree
## SEN-C-753 review pictures on a desktop (not device evidence): the pizza shift (pizza_shift.tscn) on a stand-in for the
## server's pizza commands, at pizza level 6. The counter with the recipe book key; a customer asking for a recipe not
## found out yet by its clues (the Clue? key); the bench with the mushrooms in hand in their first uses (the dashed
## circles) and the cheese spread over them (seen through it); a pretend settlement of a recipe found out (the new recipe,
## the XP, an ingredient off on the cheese side), the shift's summary with a level up and the recipe book. Nothing is
## graded here: the settlement is the stand-in's. Run in a window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --rendering-driver opengl3 --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/pizza_c753_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const RECIPE_HALF := {"sauce": "tomato", "cheese": true, "toppings": {"mushroom": "normal", "onion": "normal", "pepper": "normal"}, "season": []}
const ORDER := {"look_seed": 2203, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false,
	"halves": {"L": RECIPE_HALF, "R": RECIPE_HALF}, "slices": 6, "kind": "guess", "recipe": "rustic", "name": "Rustic",
	"more": ["pepper", "green"], "special": "corn", "difficulty": 3, "patience_ms": 138000,
	"oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": []}}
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
		for id in ["forest_floor", "old_friends", "sunny_day", "golden_hour", "crunch_time", "traffic_light", "little_devil"]:
			known[id] = {"learned": true, "made": 2, "best": "great"}
		known.ring_ring = {"asked": 1, "tries": [{"items": ["onion", "pepperoni", "pepper"], "right": 2}]}
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 100, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 24, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 6, "shift": null, "last_shift": null, "level": 6, "xp": 270, "recipes": known,
				"uses": {"tomato": 9, "cheese": 9, "pepperoni": 7, "mushroom": 1, "corn": 4, "pepper": 3}}}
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
				"pizza_ask":
					if p.order != null: p.order.asked = true
				"pizza_open":
					farm.energy.value = int(farm.energy.value) - 40
					p.shifts = 7
					p.shift = {"id": 7, "opened_at": int(t.ms), "size": 5, "results": [], "level": 6, "xp": 0, "mystery": 1}
					p.seq = 31
					var o: Dictionary = ORDER.duplicate(true)
					o.id = 31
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
	print("C753_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	var stand := StandIn.new(self)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": stand, "parcel_id": "p-c753-shots"})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	print("C753_COUNTER tools=%s" % [page.tools.keys()])
	await _shot("01_counter_recipe_book_key")
	page.open_book()
	await _wait(0.8)
	await _shot("02_recipe_book_level_6")
	page.close_modal()
	page._show_counter_empty()
	await _wait(0.3)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	await _wait(0.4)
	var line := 0
	while not page.talk.is_last():
		await _shot("03_guess_order_line_%d" % line)
		line += 1
		ms += 1500
		page.talk.tap()
		await process_frame
	await _wait(0.4)
	await _shot("03_guess_order_last_line_clue_key")
	await page.ask_again()
	await _wait(0.4)
	while not page.talk.is_last():
		page.talk.tap()
		await process_frame
	await _wait(0.3)
	await _shot("04_clue_one_more_word")
	await page._take_order()
	await _wait(0.6)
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
		if tray.id == "mushroom": tray.picked.emit()
	await _wait(0.4)
	for spot in [Vector2(-0.3, 0.33), Vector2(-0.6, 0.0)]:
		page.bench_press(_at(page, spot.x, spot.y))
		page.bench_release(_at(page, spot.x, spot.y))
	await _wait(0.4)
	print("C753_HINT %s" % [page._dough.hint])
	await _shot("05_mushroom_first_uses_dashed_hint")
	page.pick_tool("cheese", "mozzarella")
	y = -0.8
	while y <= 0.81:
		page.bench_press(_at(page, -0.85, y))
		for k in range(1, 9): page.bench_drag(_at(page, -0.85 + 1.7 * k / 8.0, y))
		page.bench_release(_at(page, 0.85, y))
		y += 0.16
	await _wait(0.4)
	print("C753_UNDER %s" % [page.work.points("top")])
	await _shot("06_cheese_over_mushrooms_seen_through")
	page.verdict_s = 60.0
	page.result_hold_s = 60.0
	page.step = "result"
	page.show_result({"order_id": 31, "tier": "great", "parts": {"toppings": 0.9, "sauce": 1.0, "cheese": 1.0, "bake": 1.0, "slices": 1.0,
		"box": 1.0}, "coins": 23, "tip": 2, "mood": "happy", "xp": 21.0, "learned": "rustic",
		"guess": {"right": 3, "of": 3, "extra": false}, "wrong": [["onion", "layer"]]}, "Rustic")
	await _wait(0.6)
	await _shot("07_found_out_verdict")
	page.show_result_card()
	await _wait(0.8)
	await _shot("08_result_new_recipe_xp_wrong_side")
	page.close_modal()
	stand.farm.pizza.level = 7
	page.farm = stand.farm.duplicate(true)
	page.show_summary({"id": 7, "opened_at": ms, "closed_at": ms + 600000, "end": "done", "size": 5, "coins": 104, "tip": 8,
		"results": [{"no": 1, "order_id": 31, "result": "served", "tier": "great", "coins": 25, "tip": 2},
			{"no": 2, "order_id": 32, "result": "served", "tier": "perfect", "coins": 30, "tip": 4},
			{"no": 3, "order_id": 33, "result": "served", "tier": "great", "coins": 18, "tip": 2},
			{"no": 4, "order_id": 34, "result": "dropped"},
			{"no": 5, "order_id": 35, "result": "served", "tier": "okay", "coins": 31, "tip": 0}],
		"xp": 38, "level_from": 6, "level": 7, "learned": ["rustic"]})
	await _wait(0.8)
	await _shot("09_summary_level_up_pineapple")
	print("C753_DONE")
	quit()
