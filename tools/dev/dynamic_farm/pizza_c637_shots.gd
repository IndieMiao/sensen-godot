extends SceneTree
## SEN-C-637 review pictures on a desktop (not device evidence): the pizza customer saying their order a line at a time
## (pizza_shift.tscn on a stand-in for the server's pizza commands). A half and half order with a change of mind: every
## line of the order (the triangle until the last, the keys with it), What?'s lines, the change of mind's lines over the
## bench, then (a pretend settlement, nothing graded) the verdict's lines. Prints each line with its index and the moment
## pizza_talk carried. Run in a window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 720x1280x24" godot --path <project> --rendering-driver opengl3 --resolution 720x1280 \
##     --script res://tools/dev/dynamic_farm/pizza_c637_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")
const ORDER := {"look_seed": 1171, "personality": "easygoing", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"mushroom": "normal", "corn": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": true, "toppings": {"corn": "normal"}, "season": []}}, "slices": 6, "special": "corn",
	"difficulty": 5, "twist": {"after": "sauce", "half": "R", "topping": "pepperoni", "amount": "few"},
	"oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": []}}
var out := ""
var ms := 1000000
var store: StandIn

## Opening the shop and the customer's moment are answered; nothing is graded.
class StandIn extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	var talks: Array = []
	func _init(test: Object) -> void:
		t = test
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 100, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 60, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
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
					talks.append(c.duplicate())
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
	print("C637_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

## Every line of the card on screen, one picture each, a tap on the screen between them.
func _lines(page: Control, card: Control, prefix: String) -> void:
	while true:
		await _wait(0.5)
		var keys: Array = card.keys.values().filter(func(k): return k.is_visible_in_tree()).map(func(k): return str(k.name))
		print("C637_LINE %s %d/%d lines=%d keys=%s patience=%.3f talk_ms=%s: %s" % [prefix, card.at + 1, card.lines.size(),
			card.line_count(), keys, page.ticket.patience, page.order.get("talk_ms", "-"), card.line])
		await _shot("%s_%02d" % [prefix, card.at + 1])
		if card.is_last(): return
		ms += 1500
		var was: int = card.at
		if prefix == "01_order":
			# A real click on the screen above the words, through the window's input (the order's lines).
			for pressed in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_LEFT
				e.pressed = pressed
				e.position = Vector2(root.get_visible_rect().size.x * 0.5, 300.0)
				e.global_position = e.position
				Input.parse_input_event(e)
				await process_frame
			await _wait(0.2)
			print("C637_CLICK %d -> %d" % [was, card.at])
		if card.at == was: card.tap()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	store = StandIn.new(self)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": store, "parcel_id": "p-c637-shots"})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	await _wait(0.6)
	await _lines(page, page.talk, "01_order")
	print("C637_TALK sent=%s" % [store.talks])
	await page.ask_again()
	await _lines(page, page.talk, "02_what")
	await page._take_order()
	await _wait(0.6)
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))
	await _wait(0.4)
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.5, 0.0))
	page.bench_drag(_at(page, 0.5, 0.0))
	page.bench_release(_at(page, 0.5, 0.0))
	page.pick_tool("topping", "corn")
	await _wait(0.4)
	var twist: Control = page.find_child("TwistCard", true, false)
	if twist != null: await _lines(page, twist, "03_change_of_mind")
	page.close_modal()
	# A pretend settlement (nothing graded): the verdict's lines.
	page.verdict_s = 60.0
	page.show_result({"order_id": 1, "tier": "great", "parts": {"toppings": 1.0, "sauce": 1.0, "cheese": 1.0, "bake": 0.7, "slices": 1.0,
		"box": 1.0}, "coins": 18, "tip": 2, "mood": "happy"}, "Mushroom & Corn / Corn")
	await _wait(0.4)
	await _lines(page, page.talk, "04_verdict")
	print("C637_DONE")
	quit()
