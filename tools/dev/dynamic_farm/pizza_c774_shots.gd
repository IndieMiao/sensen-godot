extends SceneTree
## SEN-C-774 review pictures on a desktop (not device evidence): the North Beach pizzaiolo's greeting with its Short shift
## key under Work (LOCK-16 复议 SEN-Q-1231), and the pizza shift (pizza_shift.tscn) opened from it on a stand-in for the
## server's pizza commands: the counter's Open shop at the short shift's 24 Energy, the same Energy card (LOCK-09) at 23,
## the short shift's first customer after opening at 30 (6 left), and its summary of three. Nothing is graded here: the
## settlement is the stand-in's. Run in a window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --rendering-driver opengl3 --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/pizza_c774_shots.gd -- <new empty dir>
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
## Loaded at run time (its portraits need the project's autoloads, as test_parcel_pizzeria loads it).
var Greeting: GDScript
const HALF := {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []}
const ORDER := {"look_seed": 1774, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false,
	"halves": {"L": HALF, "R": HALF}, "slices": 6, "kind": "named", "recipes": ["pepperoni"], "name": "Pepperoni",
	"special": "corn", "difficulty": 2, "patience_ms": 120000,
	"oven": {"side": 0, "strength": 0.6, "width": 0.12, "ms": 9000, "flares": []}}
var out := ""
var ms := 1000000

## Opening the shop (short or not, as the server takes it: 24 for 3 or 40 for 5) and the customer's moment are answered.
class StandIn extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	var opens: Array = []
	func _init(test: Object) -> void:
		t = test
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 23, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 30, "order": null, "served": 24, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 6, "shift": null, "last_shift": null, "level": 3, "xp": 90,
				"recipes": {"forest_floor": {"learned": true, "made": 2, "best": "great"}}, "uses": {"tomato": 9, "cheese": 9, "pepperoni": 7}}}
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
					opens.append(c.duplicate())
					var short: bool = c.get("short", false) == true
					var cost := 24 if short else 40
					if int(farm.energy.value) < cost: return _reply(false, "NO_ENERGY")
					farm.energy.value = int(farm.energy.value) - cost
					p.shifts = 7
					p.shift = {"id": 7, "opened_at": int(t.ms), "size": 3 if short else 5, "results": [], "level": 3, "xp": 0, "mystery": 0}
					if short: p.shift.short = true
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
	print("C774_SHOT ", path)

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	Greeting = load("res://scenes/dynamic_farm/pizzeria_greeting.gd")
	# 01: the greeting over a plain backdrop (the room's 3D is SEN-C-438's, unchanged): Work, and Short shift under it.
	var back := ColorRect.new()
	back.color = Color("6B5A4A")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	var g: Control = Greeting.open(root)
	await _wait(1.2)
	print("C774_GREETING keys=%s texts=%s" % [g.keys.keys(), g.keys.values().map(func(k): return k.text)])
	await _shot("01_greeting_work_and_short_shift")
	var asked := [false]
	g.short_requested.connect(func(): asked[0] = true)
	g.keys.short.activated.emit()
	await _wait(0.4)
	print("C774_SHORT_REQUESTED %s" % [asked[0]])
	back.queue_free()
	# 02–05: the page as the room opens it from Short shift (args.short).
	var stand := StandIn.new(self)
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": stand, "parcel_id": "p-c774-shots", "short": true})
	page.snapshot_dir = out.path_join("snapshots")
	page.clock = func() -> int: return ms
	root.add_child(page)
	await _wait(0.8)
	print("C774_COUNTER tools=%s cost=%d chip=%d" % [page.tools.keys(), page.tools.open.cost, page.energy_chip.next_cost])
	await _shot("02_short_counter_open_shop_24")
	await page.open_shop()
	await _wait(0.8)
	print("C774_ENERGY_CARD %s opens=%s" % [page.find_child("EnergyCard", true, false) != null, stand.opens])
	await _shot("03_short_of_24_energy_card")
	page.close_modal()
	stand.farm.energy.value = 30
	await page.read_farm()
	page._show_counter_empty()
	await _wait(0.3)
	await page.open_shop()
	while not (page.step == "order" and page.talk != null): await process_frame
	await _wait(0.6)
	print("C774_OPENED opens=%s energy=%d shift=%s" % [stand.opens, int(page.energy_now().value), page.farm.pizza.shift])
	await _shot("04_short_shift_first_customer_6_left")
	# 05: the short shift's summary: three customers (a pretend settlement, the stand-in's numbers).
	page.farm = stand.farm.duplicate(true)
	page.farm.pizza.shift = null
	page.farm.pizza.order = null
	page.show_summary({"id": 7, "opened_at": ms, "closed_at": ms + 260000, "end": "done", "size": 3, "coins": 79, "tip": 5, "short": true,
		"results": [{"no": 1, "order_id": 31, "result": "served", "tier": "perfect", "coins": 30, "tip": 4},
			{"no": 2, "order_id": 32, "result": "served", "tier": "great", "coins": 19, "tip": 1},
			{"no": 3, "order_id": 33, "result": "served", "tier": "great", "coins": 30, "tip": 0}],
		"xp": 16, "level_from": 3, "level": 3, "learned": []})
	await _wait(0.8)
	await _shot("05_short_shift_summary_three")
	print("C774_DONE")
	quit()
