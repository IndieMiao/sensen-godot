extends SceneTree
## C-439 / C-440 end to end on this checkout's own server (server/tools/dynamicfarm_qa_server.ts, memory stores): the
## pizza shift page driven headless through the real remote store, so every opening, refusal and grade is SEN-C-437's
## code as SEN-C-478 changed it. A new account claims a starter-zone parcel, enters, is put at Lv2 by the QA control
## port; Open shop opens the shop for 40 Energy and the shift's five walk in one after another by themselves (SEN-C-479:
## the server's three teaching orders and two more), each pizza's dough rolled out first (SEN-C-481), baked, cut and
## boxed: one made to the order (one bake), one made wrong (no cheese, a bake over), one half and half made right, one
## made right but cut a slice pair short; the fifth let go, which closes the shift and shows its summary. Checks the
## Energy (40 once, nothing back) and coins against the save and the grades and the slices part against each other; the
## wrong slice count at most Great (SEN-Q-741); the summary's coins are the coins paid. SEN-C-480: each customer says the
## server's order in their words (printed: SAID) and their verdict before the result card (VERDICT).
## Desktop, headless, real clocks (bakes take the rules' 4 s); not device evidence.
##   cd server && PORT=3975 QA_CONTROL_PORT=3976 PARCEL_GEOMETRY=0 GOOGLE_CLIENT_IDS= pnpm exec tsx tools/dynamicfarm_qa_server.ts
##   godot --headless --path . --script res://tools/dev/dynamic_farm/pizza_shift_server_e2e.gd -- http://127.0.0.1:3975/v1 http://127.0.0.1:3976
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const ZONE := "res://assets/farm/data/dynamic_farm_starter_zone.json"
var checks := 0
var failures := 0
var host: Node

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("ok   " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

func _brush(page: Control, h: String) -> void:
	var y := -0.9
	while y <= 0.91:
		var x0 := -0.95 if h != "R" else 0.07
		var x1 := 0.95 if h != "L" else -0.07
		page.bench_press(_at(page, x0, y))
		var x := x0
		while x <= x1:
			page.bench_drag(_at(page, x, y))
			x += 0.06
		page.bench_release(_at(page, x1, y))
		y += 0.1

## SEN-C-481: the dough out of its bowl onto the board and rubbed out flat before anything goes on.
func _ready_dough(page: Control) -> void:
	page.drag_dough(page.bowl.get_global_rect().get_center().lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))
	_check(page.work.dough == "flat", "the dough rolled out on the board")

## The pizza the order asks for (`right`), or one made wrong: no cheese anywhere (and a bake over, see _serve_one).
func _make(page: Control, right: bool) -> void:
	var o: Dictionary = page.order
	var r: Dictionary = page.rules
	for h in ["L", "R"]:
		var w := Shop.want(o, h)
		if w.sauce != null:
			page.pick_tool("sauce", str(w.sauce))
			_brush(page, h)
		if w.cheese and right:
			page.pick_tool("cheese", "mozzarella")
			_brush(page, h)
		var row := 0
		for id in w.toppings:
			var span: Array = r.amounts[str(w.toppings[id])]
			var n := int(span[0]) + (int(span[1]) - int(span[0])) / 2
			page.pick_tool("topping", str(id))
			for k in n:
				var x := (-0.55 if h == "L" else 0.55) + (0.12 if k % 2 else -0.12)
				var y := -0.7 + 0.2 * k + row * 0.07
				page.bench_press(_at(page, x, y))
				page.bench_release(_at(page, x, y))
			row += 1
		var pinches := int(r.amounts.get(Shop.season_amount(r, o), [1, 1])[0])
		for id in w.season:
			page.pick_tool("season", str(id))
			var x := -0.4 if h == "L" else 0.4
			for k in pinches:
				page.bench_press(_at(page, x, 0.6 - 0.15 * k))
				page.bench_release(_at(page, x, 0.6 - 0.15 * k))

## A swipe across the pizza along `deg` (the dough's degrees).
func _swipe(page: Control, deg: float) -> void:
	var d := Vector2.from_angle(deg_to_rad(deg)) * 1.3
	page.bench_press(_at(page, -d.x, -d.y))
	page.bench_drag(_at(page, 0.0, 0.0))
	page.bench_release(_at(page, d.x, d.y))

## A finger from `from` to `to` (screen) on the bench.
func _drag(page: Control, from: Vector2, to: Vector2) -> void:
	page.bench_press(from)
	for k in range(1, 7): page.bench_drag(from.lerp(to, k / 6.0))
	page.bench_release(to)

## Cut along the order's guide lines (all, or one fewer: a slice pair short), box it: the pizza dragged into the box
## (C-482), which closes and seals it.
func _cut_and_box(page: Control, slices_right: bool) -> void:
	if page.tools.has("slice"):
		page._tool_pressed("slice")
		await _frames(3)
		var lines: Array = Shop.guide_lines(page.order)
		if not slices_right: lines = lines.slice(0, lines.size() - 1)
		for deg in lines: _swipe(page, float(deg))
	if page.tools.has("box_it"):
		page._tool_pressed("box_it")
		await _frames(3)
		_drag(page, _at(page, 0.0, 0.0), page._dough.get_parent().get_global_transform_with_canvas().origin)
		await _wait(1.3)
	elif page.tools.has("serve"): page._tool_pressed("serve")
	await _frames(3)

## The shift's next customer at the counter (Open shop first on the empty counter); false when none came.
func _next_customer(page: Control) -> bool:
	if page.step == "counter" and page.tools.has("open"): await page.open_shop()
	var until := Time.get_ticks_msec() + 30000
	while not (page.step == "order" and page.talk != null) and Time.get_ticks_msec() < until: await process_frame
	return page.step == "order"

func _serve_one(page: Control, right: bool, slices_right := true) -> Dictionary:
	_check(await _next_customer(page), "customer #%d at the counter" % int(page.order.get("no", 0)))
	print("SAID ", page.talk.line if page.talk != null else "-")
	_check(page.talk != null and page.talk.line == Talk.order_line(page.rules, page.order), "#%d says the server's order in their words"
		% int(page.order.get("no", 0)))
	await page._take_order()
	await _frames(4)
	_ready_dough(page)
	_make(page, right)
	await _frames(2)
	page._tool_pressed("bake")
	await _frames(3)
	var n: int = Shop.bakes_wanted(page.order) + (0 if right else 1)
	for i in n:
		page.start_bake()
		await _wait(page.bake_time() / 1000.0 + 0.3)
	await _cut_and_box(page, slices_right)
	# The hand-over (C-482): the box on the counter dragged to the customer.
	_drag(page, page._box.get_global_transform_with_canvas().origin, page._customer_rect().get_center())
	var until := Time.get_ticks_msec() + 30000
	while page.step != "result" and Time.get_ticks_msec() < until: await process_frame
	print("VERDICT ", page.talk.line if page.talk != null else "-")
	_check(page.talk != null and page.talk.line == Talk.verdict_line(Shop.last_of(page.farm), page.order) and page._modal == null,
		"the verdict before the result card")
	return Shop.last_of(page.farm)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var base := args[0] if args.size() > 0 else "http://127.0.0.1:3975/v1"
	var control_base := args[1] if args.size() > 1 else "http://127.0.0.1:3976"
	host = Node.new()
	root.add_child(host)
	var client := ApiClient.new(base, ApiClient.make_http_transport(host))
	var control := ApiClient.new(control_base, ApiClient.make_http_transport(host))
	var reg := await client.request("POST", "/auth/email/register", {"email": "pizza-e2e-%d@example.com" % Time.get_ticks_usec(),
		"password": "pizza e2e pass", "display_name": "PizzaE2e"})
	_check(reg.is_success(), "register on the QA server")
	client.token = str(reg.json.get("token", ""))
	var zone: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONE)).zones[0]
	var parcel := ""
	for id in zone.parcels:
		if Array(zone.get("too_small", [])).has(id): continue
		var c := await client.request("POST", "/parcels/claim", {"dataset_version": zone.dataset_version, "parcel_id": id, "center": zone.parcels[id]})
		if c.is_success():
			parcel = str(id)
			break
	_check(parcel != "", "claim a starter-zone parcel")
	var store := RemoteStore.new(client, parcel, str(zone.dataset_version))
	var entered: Dictionary = await store.enter()
	var lv := await control.request("POST", "/qa/test-save", {"set": {"level": 2}})
	_check(entered.get("ok", false) and lv.is_success(), "first entry, then Lv2 (the pizzeria's level)")
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": store, "parcel_id": parcel})
	page.snapshot_dir = "user://pizza_shift_e2e"
	root.add_child(page)
	await _wait(1.0)
	var energy0: int = page.energy_now().value
	var coins0 := int(page.farm.get("coins", 0))
	_check(page.step == "counter", "the empty counter (energy %d, coins %d)" % [energy0, coins0])
	var first := await _serve_one(page, true)
	print("FIRST order ", page.farm.pizza.get("last"))
	_check(first.get("result") == "served" and first.get("tier") == "perfect", "the first teaching order made to the order: Perfect (%s, %s)" % [first.get("tier"), first.get("score")])
	_check(int(page.farm.coins) == coins0 + int(first.coins), "the coins are the server's: +%d" % int(first.coins))
	_check(page.energy_now().value == energy0 - 40 and int(first.get("energy", -1)) == 0 and not first.has("item"),
		"40 Energy to open the shop, nothing back, no item")
	_check(int(first.get("no", 0)) == 1 and int(first.get("served_ms", 0)) > 0 and int(Shop.order_of(page.farm).get("no", 0)) == 2,
		"#1 of the shift, its time kept; #2 waiting")
	var second := await _serve_one(page, false)
	print("SECOND order ", page.farm.pizza.get("last"))
	_check(second.get("result") == "served" and int(second.score) < int(first.score) and second.tier != "perfect",
		"the second made wrong (no cheese, a bake over): a lower grade (%s, %s)" % [second.get("tier"), second.get("score")])
	var third := await _serve_one(page, true)
	print("THIRD order ", page.farm.pizza.get("last"))
	_check(third.get("result") == "served" and third.get("tier") == "perfect", "the half and half made right: Perfect (%s, %s)" % [third.get("tier"), third.get("score")])
	_check(Dictionary(first.get("parts", {})).get("slices") == 1.0 and Dictionary(first.get("parts", {})).get("box") == 1.0
		and Dictionary(third.get("parts", {})).get("slices") == 1.0, "cut along the guide lines and sealed: the server's slices and box parts are full")
	var fourth := await _serve_one(page, true, false)
	print("FOURTH order ", page.farm.pizza.get("last"))
	_check(fourth.get("result") == "served" and int(fourth.score) < int(first.score) and float(Dictionary(fourth.parts).get("slices", 1.0)) < 1.0
		and fourth.get("tier") != "perfect" and int(fourth.get("tip", -1)) == 0,
		"made right but a slice pair short: the slices part down and at most Great, no tip (SEN-Q-741) (%s, %s, slices %s)" % [fourth.get("tier"), fourth.get("score"),
			Dictionary(fourth.get("parts", {})).get("slices")])
	_check(await _next_customer(page), "customer #5 at the counter by itself")
	var before: int = page.energy_now().value
	await page._let_go()
	var sum: Dictionary = Shop.state_of(page.farm).get("last_shift", {})
	_check(Shop.last_of(page.farm).get("result") == "dropped" and page.energy_now().value == before, "the fifth let go: no Energy back")
	var until := Time.get_ticks_msec() + 15000
	while page.step != "summary" and Time.get_ticks_msec() < until: await process_frame
	_check(Shop.shift_of(page.farm).is_empty() and Shop.order_of(page.farm).is_empty() and str(sum.get("end", "")) == "done"
		and Array(sum.get("results", [])).size() == 5 and page.step == "summary" and page.find_child("ShiftCard", true, false) != null,
		"five done: the shift closed, its summary shown")
	_check(int(page.farm.coins) == coins0 + int(sum.get("coins", -1)), "the summary's coins are the coins paid")
	print("PIZZA_SHIFT_E2E checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
