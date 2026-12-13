extends SceneTree
## C-439 / C-440 / C-479: the pizza shift page (scenes/dynamic_farm/pizza_shift.tscn) headless, on a stand-in for the
## server's pizza commands that keeps SEN-C-437's contract as SEN-C-478 changed it (base_version, pizza_open taking 40
## Energy once for a shift of 5, SHIFT_OPEN, NO_ENERGY, the next customer waiting 1.5 s after a serve or a let go,
## pizza_close, NO_ORDER, ORDER_MISMATCH, TOO_FAST with the slicing's 2 s, no Energy back, the settlement in `pizza.last`
## and the shift's summary in `pizza.last_shift`) and can lose a request before or after applying it. Its grade is
## whatever the test sets: the page only shows what comes back. SEN-C-483 (the owner's SEN-Q-768, plan one): its orders
## carry their brick oven (the fire on the right, a skilled oven with a flare) and the page's oven is pushed in, turned
## by circling the pizza, flares, and pulled out once, straight to the cutting board; the record sent is one the server
## takes, also when a frame runs long while the pizza turns or when the pizza comes out before the oven's shortest time
## (a pull too soon does nothing, a pause too soon puts it back on the peel unbaked); the next pizza's dough raw again;
## every customer's patience round their face on the ticket; the tip beside its mood face. Checked: Open shop opens the shop once and the Energy follows the save; no key to call a
## customer and no count of the five; after a result or a let go the customer walks out and the shift's next walks in
## by itself, the pause counted from their departure, nothing sent and no Energy; the order's number its place in the
## shift; SEN-C-480: the customer's words once they stand at the counter (Okay!, What?, Let customer go; no picture or
## list of the order; the card its own height from its first frame), What? said plainly (a vague order's pizza_ask),
## letting them go from their words, the ticket's words, a change of mind said once the sauce is on (or at Bake), the
## verdict before the result card; SEN-C-637: all of it a line at a time (a tap on the words, round them or on the screen
## for the next, SEN-C-673: a finger's touch and the mouse Godot emulates from it one tap; the keys and Okay! only with the last line, a small triangle before it; every line the customer can say
## in two lines at most on the narrowest card; the patience and pizza_talk from the last line); taking the order; brushing and putting toppings with nothing marked, dimmed or
## counted; leaving mid-pizza and continuing it with the same pizza; the app dying mid-pizza and coming back to the
## same shift and order; the brick oven; the cutting board
## (the slices cut with no target, swipes that are and are not cuts, snapping onto the order's lines without drawing
## them; C-482: a zigzag is one straight cut from its two ends, previewed as the line then drawn and counted); the
## box (C-482: no Seal the box, the pizza dragged into the box packs it and the lid closes by itself, a drop beside it
## goes back, leaving and continuing at the box, on to the counter); the hand-over (C-482: no Hand it over, the box
## dragged to the customer, a drop elsewhere goes back, handed over once); its submission (grids, points,
## the bake record, cuts, the box, moments in the server's order, sent once past the shortest time); the result from the
## save (after the verdict: the pizza's name, a tip its own item beside the coins with the mood, no part marks, no item, no Energy
## back, no keys); letting the customer go (no Energy back, the next customer in); a failed hand-over kept and retried (paid
## once even when the first one did get through); the fifth closing the shift, its summary (each customer, the coins,
## the tips) and Open shop again; a lost opening read back before opening again (no second charge); Leave shop with a
## shift open asking first (the Energy not given back), Cancel, then the shop closed (`pizza_close`) and the page gone;
## Later and the hand-over sent on the next visit; an order that ran out while away (Customer left, then the summary
## with that customer in it, C-478#24); the Energy card when short; the
## system Back through the AppRouter (the pause key); continuing at the oven; on a phone and on wide screens (SEN-C-447)
## the customer's lines clear of the cards and back by their head when a card goes, the heat gauge on screen and clear
## of the step dots with the view closed in on the oven, the oven's hints whole on the screen (C-499), the phone's places as they were; an order
## asking for more trays than fit across (SEN-C-449): every one there, whole on the screen in two rows (C-499), the last one's
## seasoning dragged onto the pizza; a pull too soon shakes the pizza with a buzz, no words; the pizza carried over the open
## lid drawn over it; a shift whose last customer ran out with nothing kept: Customer left, then the summary (C-499).
## C-506: a hand-over the server finds run out says so once, then the summary (no Customer left after it); the lower
## row's lifted ingredient stays under the upper row; carried over the box's top the pizza is not under the slices card.
## SEN-C-481: the bench starts with a ball of dough in its bowl and nothing in hand, Bake the only key; nothing goes on
## before the ball is on the board and rubbed out; the sauce drawn is the samples scored, along the strokes; no dimmed
## half, badge or count; a tray in hand lifts and a second tap puts it back; every tap is a piece (close together too),
## 8 pineapple 8, 4 herbs 4, one dragged off one fewer on its half; held still with something in hand it is put down as
## a tap (C-499); SEN-C-694: no bin and no Undo key, with nothing in hand neither a hold nor a drag takes the pizza up,
## Start over from the pause layer the same order again from a new ball, nothing sent, no Energy; the bowl at the foot
## on every screen; the customer's words just under their face (the tail's tip under the chin), in the upper half of
## the screen, the card's top kept as the lines come.
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Talk = preload("res://modules/dynamic_farm/pizza_talk.gd")
const TalkTest = preload("res://tests/dynamic_farm/test_pizza_talk.gd")
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_pizza_shift_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
const T0 := 1796385000000
const ORDER := {"look_seed": 2919301147, "personality": "easygoing", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": false, "toppings": {}, "season": []}}, "slices": 6, "special": "corn", "difficulty": 4,
	"oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": [[3000, 2000]]}, "patience_ms": 121000,
	"name": "Cheeseless Margherita / Pepperoni"}
## SEN-C-480: a vague whole pizza whose customer changes their mind (a server never puts both on one order; the page
## does not mind).
const TWISTED := {"look_seed": 77, "personality": "regular", "critic": false, "vague": true, "asked": false, "split": false,
	"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"corn": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": true, "toppings": {"corn": "normal"}, "season": []}},
	"twist": {"after": "sauce", "half": "L", "topping": "mushroom", "amount": "few"}, "bake": 2, "slices": 6, "special": "corn",
	"difficulty": 5, "name": "Corn"}
## SEN-C-449: the most trays an order can ask for (a veteran's, difficulty 11): cream, three toppings and both
## seasonings on one half, three other toppings on the other: 11 trays.
const MOST_TRAYS := {"look_seed": 2919301147, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "cream", "cheese": true, "toppings": {"pepperoni": "normal", "mushroom": "normal", "corn": "normal"},
		"season": ["chili", "herbs"]}, "R": {"sauce": "tomato", "cheese": true, "toppings": {"pepper": "normal", "onion": "normal",
		"olive": "normal"}, "season": []}}, "slices": 6, "special": "corn", "difficulty": 11,
	"oven": {"side": 0, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": []}}
const TRAY_WELL := 56.0
var checks := 0
var failures := 0
## The order the stand-in server hands out on the next call.
var next_order: Dictionary = ORDER
## The server's clock and the page's (ms).
var ms := T0
var tier := "perfect"

## The server's pizza commands on one parcel save (SEN-C-437's contract; the grade is the test's `tier`).
## `lose`: "drop" the next request is lost before the server sees it; "after" it is applied and its reply lost.
class FakeStore extends RefCounted:
	var t: Object
	var farm := {}
	var version := 1
	var log: Array = []
	var lose := ""
	var calls := 0
	## The next hand-over refused as the server refuses a pizza it does not take (PIZZA_INPUT), once.
	var refuse := false
	## The order runs out (the server's settlePizza at the batch's start) just before the next hand-over, once (C-506).
	var expire := false
	var served: Array = []
	## Every pizza_talk taken (SEN-C-504); a server from before it refuses any batch with one as SCHEMA (no save).
	var talks: Array = []
	## Every pizza_open taken (SEN-C-774: with or without `short`).
	var opens: Array = []
	var old_server := false
	func _init(test: Object) -> void:
		t = test
		farm = {"v": 1, "level": 2, "coins": 100, "bag": {}, "energy": {"value": 100, "at": int(t.ms), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 0, "perfect_streak": 0, "recent": [], "day": {"key": null, "critic": 0},
				"last": null, "sig": 0, "shifts": 0, "shift": null, "last_shift": null, "level": 2, "xp": 40, "recipes": {}, "uses": {}}}
	func _now() -> int: return int(t.ms)
	func _reply(ok: bool, code := "") -> Dictionary:
		var r := {"ok": ok, "code": code, "index": 0, "farm": farm.duplicate(true), "farm_version": version, "server_time": _now()}
		return r
	func read() -> Dictionary:
		log.append("read")
		if lose == "read":
			lose = ""
			return {"ok": false, "code": "NETWORK", "index": 0}
		return _reply(true)
	func send(base: int, commands: Array) -> Dictionary:
		for c in commands: log.append(c.type)
		if old_server and commands.any(func(c): return c.type == "pizza_talk"):
			return {"ok": false, "code": "SCHEMA", "server_time": _now()}
		if lose == "drop":
			lose = ""
			return {"ok": false, "code": "NETWORK", "index": 0}
		if base != version: return _reply(false, "VERSION_CONFLICT")
		if expire and commands.any(func(c): return c.type == "pizza_serve") and farm.pizza.order != null:
			expire = false
			_expire()
		# The batch is one: a refusal leaves the save as it was (SEN-C-504: the kept pizza_talk first).
		var before: Dictionary = farm.duplicate(true)
		for c in commands:
			var refused := _apply(c)
			if refused != "":
				farm = before
				return _reply(false, refused)
		version += 1
		if lose == "after":
			lose = ""
			return {"ok": false, "code": "NETWORK", "index": 0}
		return _reply(true)
	func _apply(c: Dictionary) -> String:
		var p: Dictionary = farm.pizza
		var e: Dictionary = farm.energy
		match c.type:
			"pizza_open":
				if p.shift != null: return "SHIFT_OPEN"
				if p.order != null: return "ORDER_OPEN"
				# SEN-C-774: `short` opens the 3-customer short shift for 24 (the rules' short_shift, as the server reads it).
				var short: bool = c.get("short", false) == true
				var cost := 24 if short else 40
				if int(e.value) < cost: return "NO_ENERGY"
				e.value = int(e.value) - cost
				p.shifts = int(p.shifts) + 1
				p.shift = {"id": p.shifts, "opened_at": _now(), "size": 3 if short else 5, "results": []}
				if short: p.shift.short = true
				opens.append(c.duplicate())
				_next(_now())
				calls += 1
			"pizza_serve":
				if p.order == null: return "NO_ORDER"
				if int(c.order_id) != int(p.order.id): return "ORDER_MISMATCH"
				var oven_ms := 3000 if c.pizza.get("bake") is Dictionary else 4000 * Array(c.pizza.get("bakes", [])).size()
				# The server's bakeRefusal: no bake under the oven's min_ms (less its 250 ms slack).
				var sent_bake = c.pizza.get("bake")
				if refuse or sent_bake is Dictionary and int(sent_bake.out_ms) - int(sent_bake.in_ms) < 2750:
					refuse = false
					return "PIZZA_INPUT"
				if _now() - int(p.order.at) < 8000 + oven_ms + 2000: return "TOO_FAST"
				served.append(c.pizza.duplicate(true))
				# The tip by the mood at the hand-over and the grade (SEN-Q-768's table), as the server pays it.
				var rules := Shop.rules()
				var mood := Shop.mood_of(rules, p.order, _now() - int(p.order.at))
				var grade: int = ["perfect", "great", "okay", "bad"].find(t.tier)
				var tip := int(rules.patience.tips[mood][grade])
				var coins: int = {"perfect": 26, "great": 18, "okay": 10, "bad": 4}[t.tier] + tip
				p.last = {"order_id": int(p.order.id), "result": "served", "at": _now(), "score": 95, "tier": t.tier,
					"parts": {"toppings": 1, "sauce": 1, "cheese": 0.9, "bake": 1, "slices": 1, "box": 1}, "coins": coins, "tip": tip, "mood": mood,
					"energy": 0, "served_ms": _now() - int(p.order.at)}
				farm.coins = int(farm.coins) + coins
				p.served = int(p.served) + 1
				_after("served", coins, tip)
			"pizza_talk":
				# SEN-C-504: the first moment the customer had said their order, never later than now or talk_max_ms after
				# their first line (SEN-C-647: first_ms, at most walk_max_ms, never later than that moment or now).
				if p.order == null: return "NO_ORDER"
				if int(c.order_id) != int(p.order.id): return "ORDER_MISMATCH"
				talks.append(c.duplicate())
				if not p.order.has("talk_ms"):
					var pt: Dictionary = Shop.rules().patience
					var spoke := maxi(0, mini(int(c.at_ms), _now() - int(p.order.at)))
					var first := mini(mini(int(c.get("first_ms", 0)), int(pt.get("walk_max_ms", 0))), spoke)
					p.order.talk_ms = mini(spoke, first + int(pt.talk_max_ms))
			"pizza_ask":
				if p.order == null: return "NO_ORDER"
				if int(c.order_id) != int(p.order.id): return "ORDER_MISMATCH"
				p.order.asked = true
			"pizza_drop":
				if p.order == null: return "NO_ORDER"
				if int(c.order_id) != int(p.order.id): return "ORDER_MISMATCH"
				p.last = {"order_id": int(p.order.id), "result": "dropped", "at": _now()}
				_after("dropped", 0)
			"pizza_close":
				if p.shift == null: return "NO_SHIFT"
				if int(c.shift_id) != int(p.shift.id): return "SHIFT_MISMATCH"
				p.order = null
				_close("closed")
		return ""
	## The shift's next customer, at the counter at `at`.
	func _next(at: int) -> void:
		var p: Dictionary = farm.pizza
		p.seq = int(p.seq) + 1
		var o: Dictionary = t.next_order.duplicate(true)
		o.id = p.seq
		o.no = Array(p.shift.results).size() + 1
		o.at = at
		p.order = o
	## One customer done: into the shift, then the next 1.5 s later, or the shift closed after the fifth.
	func _after(result: String, coins: int, tip := 0) -> void:
		var p: Dictionary = farm.pizza
		var o: Dictionary = p.order
		p.order = null
		if p.shift == null: return
		var entry := {"no": int(o.get("no", 0)), "order_id": int(o.id), "result": result}
		if result == "served": entry.merge({"tier": t.tier, "coins": coins, "tip": tip})
		p.shift.results.append(entry)
		if Array(p.shift.results).size() < int(p.shift.size):
			_next(_now() + 1500)
			return
		_close("done")
	## The open order run out (the server's settlePizza): let go, the shift closed as expired, no Energy back.
	func _expire() -> void:
		var p: Dictionary = farm.pizza
		p.last = {"order_id": int(p.order.id), "no": int(p.order.get("no", 0)), "result": "expired", "at": _now()}
		p.order = null
		if p.shift != null: _close("expired")
	## The shift's summary (coins with the tips), the shift closed.
	func _close(end: String) -> void:
		var p: Dictionary = farm.pizza
		var rows: Array = p.shift.results
		p.last_shift = {"id": p.shift.id, "opened_at": p.shift.opened_at, "closed_at": _now(), "end": end, "size": p.shift.size,
			"coins": rows.reduce(func(a, r): return a + int(r.get("coins", 0)), 0),
			"tip": rows.reduce(func(a, r): return a + int(r.get("tip", 0)), 0), "results": rows}
		p.shift = null

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _frames(n := 3) -> void:
	for i in n: await process_frame

func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout

## Frames until `cond` holds (at most `seconds`); whether it does.
func _until(cond: Callable, seconds := 8.0) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not cond.call() and Time.get_ticks_msec() < end: await process_frame
	return cond.call()

func _open(store: FakeStore, short := false) -> Control:
	var page: Control = (load(SCENE) as PackedScene).instantiate()
	page.setup({"store": store, "parcel_id": PARCEL, "short": true} if short else {"store": store, "parcel_id": PARCEL})
	page.clock = func() -> int: return ms - T0 + 100000
	page.snapshot_dir = DIR
	page.result_hold_s = 0.3
	page.next_gap_s = 0.3
	page.verdict_s = 0.3
	root.add_child(page)
	await _frames(6)
	return page

func _find(page: Node, n: String) -> Node:
	return page.find_child(n, true, false)

## A point of the dough on the screen.
func _at(page: Control, x: float, y: float) -> Vector2:
	return page._dough.get_global_transform_with_canvas() * page._dough.from_dough(Vector2(x, y))

## Brushes with the picked sauce or cheese, row by row over half h ("" both).
func _brush(page: Control, h: String) -> void:
	var y := -0.9
	while y <= 0.91:
		var x0 := -0.95 if h != "R" else 0.05
		var x1 := 0.95 if h != "L" else -0.05
		page.bench_press(_at(page, x0, y))
		var x := x0
		while x <= x1:
			page.bench_drag(_at(page, x, y))
			x += 0.06
		page.bench_release(_at(page, x1, y))
		y += 0.1

func _tap(page: Control, x: float, y: float) -> void:
	page.bench_press(_at(page, x, y))
	page.bench_release(_at(page, x, y))

## Through a new customer to the bench: Open shop on the empty counter (the shift's next walks in by itself), the walk
## in, their words, Okay!, the dough out of its bowl and rolled out.
func _to_bench(page: Control) -> void:
	if page.step == "counter" and page.tools.has("open"): await page.open_shop()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _hear(page)
	await page._take_order()
	await _frames(3)
	_ready_dough(page)

## SEN-C-637: the customer's lines tapped through (a tap on the screen away from them, each line checked to wrap in two
## lines at most) until the last is up, with its keys.
func _hear(page: Control) -> void:
	for guard in 20:
		if not is_instance_valid(page.talk): return
		_check(page.talk.line_count() <= 2, "a line in two lines at most: " + page.talk.line)
		if page.talk.is_last(): break
		page.bench_press(Vector2(page.size.x * 0.5, 140))
		page.bench_release(Vector2(page.size.x * 0.5, 140))
		await _frames(1)

## The dough out of its bowl onto the board, then rubbed out flat (SEN-C-481).
func _ready_dough(page: Control) -> void:
	var from: Vector2 = page.bowl.get_global_rect().get_center()
	page.drag_dough(from.lerp(_at(page, 0.0, 0.0), 0.5))
	page.drop_dough(_at(page, 0.0, 0.0))
	_rub(page)

## Rubs the dough on the board back and forth.
func _rub(page: Control) -> void:
	page.bench_press(_at(page, -0.4, 0.0))
	for k in 8: page.bench_drag(_at(page, 0.4 if k % 2 == 0 else -0.4, 0.04 * k))
	page.bench_release(_at(page, 0.0, 0.3))

## The last action back on the bench (a stroke or a piece) or the cutting board (a cut), as the test's own step: the
## page has no Undo key any more (SEN-C-694); the model's undo stays.
func _take_back(page: Control) -> void:
	if page.step == "cut":
		page.cuts.pop_back()
		page._refresh_cut()
	elif page.work.undo():
		page._changed()

## A swipe across the pizza at `deg` (the dough's degrees), `off` dough radii wide of the centre, from `from` radii out.
func _swipe(page: Control, deg: float, off := 0.0, from := 1.3) -> void:
	var d := Vector2.from_angle(deg_to_rad(deg))
	var side := Vector2(-d.y, d.x) * off
	var a: Vector2 = side - d * from
	var b: Vector2 = side + d * from
	page.bench_press(_at(page, a.x, a.y))
	for k in range(1, 6):
		var p := a.lerp(b, k / 6.0)
		page.bench_drag(_at(page, p.x, p.y))
	page.bench_release(_at(page, b.x, b.y))

## A finger along `points` (screen) on the bench: pressed at the first, dragged through the rest, let go at the last.
func _path(page: Control, points: Array) -> void:
	page.bench_press(points[0])
	for at in points.slice(1): page.bench_drag(at)
	page.bench_release(points[points.size() - 1])

## The middle of the open box (its PizzaSocket) and of the box on the counter, on the screen.
func _box_middle(page: Control) -> Vector2:
	return page._dough.get_parent().get_global_transform_with_canvas().origin

func _counter_box(page: Control) -> Vector2:
	return page._box.get_global_transform_with_canvas().origin

## The cutting board and the box: cuts along `lines`, Box it up, the pizza dragged into the box, on to the counter. With
## a `label` (a page of a phone's or a tablet's size) the pizza waiting by the box is checked whole on the screen, under
## the box, with the arrow from it into the box.
func _cut_and_box(page: Control, lines: Array, label := "") -> void:
	if page.step != "cut": page._tool_pressed("slice")
	await _frames(3)
	for deg in lines: _swipe(page, float(deg))
	page._tool_pressed("box_it")
	await _frames(3)
	if label != "":
		var foot: float = _at(page, 0.0, -1.0).y
		var arrow: Rect2 = page._drag_arrow.get_rect()
		_check(page.step == "box" and foot <= page.size.y and _at(page, 0.0, 1.0).y > _box_middle(page).y and page._drag_arrow.visible
			and arrow.end.y <= _at(page, 0.0, 1.0).y and arrow.position.y >= _box_middle(page).y - 1.0,
			label + ": the pizza whole on the screen under the open box, the arrow from it into the box")
	_path(page, [_at(page, 0.0, 0.0), _box_middle(page)])
	await _wait(1.2)
	await _frames(2)

## A point at `deg` round the pizza in the oven (the dough's way), `r` dough radii out, on the screen: through the peel's
## socket (squashed for the oven floor), not the turning pizza.
func _round(page: Control, deg: float, r := 0.8) -> Vector2:
	var socket: Node2D = page._dough.get_parent()
	var p: Vector2 = Vector2(cos(deg_to_rad(deg)), -sin(deg_to_rad(deg))) * page._dough.radius * r
	return socket.get_global_transform_with_canvas() * p

## The finger circling the pizza in the oven by `deg` degrees over `ms_for` ms (anticlockwise for a positive `deg`),
## the server's clock moving with it.
func _circle(page: Control, deg: float, ms_for: int) -> void:
	var steps := maxi(1, ms_for / 50)
	var a := 0.0
	page.bench_press(_round(page, a))
	for i in steps:
		a += deg / steps
		ms += 50
		page.bench_drag(_round(page, a))
		await process_frame
	page.bench_release(_round(page, a))

## A swipe down from `from` (a press there, a drag down, the release): Pad reads it as a swipe down the peel.
func _pull(page: Control, from: Vector2) -> void:
	page.bench_press(from)
	page.bench_drag(from + Vector2(0, 80))
	page._oven_swipe_down(from)
	page.bench_release(from + Vector2(0, 80))

## The hand-over (C-482): the box on the counter dragged to the customer.
func _hand_over(page: Control) -> void:
	_path(page, [_counter_box(page), page._customer_rect().get_center()])
	await _frames(1)

## A quick pizza through the oven, the cutting board and the box to the hand-over: one stroke of sauce, a bake left
## still for 9 s (pulled out), three cuts.
func _quick_to_serve(page: Control) -> void:
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.5, 0.0))
	page.bench_drag(_at(page, 0.5, 0.0))
	page.bench_release(_at(page, 0.5, 0.0))
	page._tool_pressed("bake")
	await _frames(2)
	page.push_in()
	await _frames(2)
	ms += 9000
	await _frames(2)
	page.pull_out()
	await _wait(0.8)
	await _frames(2)
	await _cut_and_box(page, [90, 30, 150])

func _run() -> void:
	Sfx.reset()
	_clean()
	var store := FakeStore.new(self)
	# A: entering reads the save; the empty counter with the bell and its price; the Energy capsule.
	var page := await _open(store)
	_check(page.step == "counter" and page.tools.keys() == ["open", "book"] and store.log == ["read"],
		"entering reads the save once: the empty counter, Open shop and the recipe book (SEN-C-753), no key to call a customer")
	_check(page.energy_chip.visible and page.energy_now().value == 100, "the Energy capsule reads the save")
	# SEN-C-753: the recipe book from the counter (the known recipes, how many are still to find at the level, the
	# ingredients open), Close back to the counter; the dashed hint only for an ingredient in its first three uses.
	page._tool_pressed("book")
	await _frames(2)
	var book := _find(page, "RecipeBook")
	_check(book != null and _find(book, "Recipe_margherita") != null and _find(book, "Recipe_pepperoni") != null
		and _find(book, "Recipe_forest_floor") == null and _find(book, "ToFind") != null and _find(book, "Item_corn") != null
		and _find(book, "Item_pepper") == null, "SEN-C-753: the recipe book at level 2: the two known, the rest to find, the trays open")
	book.closed.emit()
	await _frames(2)
	_check(_find(page, "RecipeBook") == null and page.step == "counter" and store.log == ["read"], "SEN-C-753: Close: back at the counter, nothing sent")
	_check(page.hint_for({"kind": "topping", "id": "mushroom"}) == {"id": "mushroom", "where": "even", "n": 5}
		and page.hint_for({"kind": "sauce", "id": "tomato"}) == {"id": "tomato", "where": "cover"}
		and page.hint_for({"kind": "season", "id": "chili"}).n == 3 and page.hint_for({}).is_empty(),
		"SEN-C-753: first uses: the area and a circle a piece (normal amount 5 a half; pinches at least 3)")
	page.farm.pizza.uses = {"mushroom": 3}
	_check(page.hint_for({"kind": "topping", "id": "mushroom"}).is_empty() and not page.hint_for({"kind": "topping", "id": "pepperoni"}).is_empty(),
		"SEN-C-753: from the fourth use nothing is drawn")
	page.farm.pizza.uses = {}
	_check(page.tools.open.cost == 40 and page.tools.open.text == "Open shop" and page.energy_chip.visible,
		"Open shop shows the rules' 40 Energy")
	# B: opening the shop.
	await page.open_shop()
	_check(store.calls == 1 and page.energy_now().value == 60 and int(page.order.id) == 1 and int(page.order.no) == 1,
		"Open shop is one pizza_open; the server's Energy comes back; the shift's #1")
	_check(page.step == "order" and page.talk == null, "walking in: nothing said yet (the words wait for the customer to stand)")
	await _until(func(): return page.step == "order" and page.talk != null)
	var talk: Control = page.talk
	var said_lines: Array = Talk.order_lines(page.rules, page.order)
	# SEN-C-637: a line at a time; the keys wait for the last; the patience waits for it too.
	await _frames(1)
	var keys_hidden: bool = talk.keys.values().all(func(k): return not k.is_visible_in_tree())
	_check(said_lines.size() >= 3 and talk.lines == said_lines and talk.line == said_lines[0] and talk.at == 0 and keys_hidden
		and _find(talk, "More").visible and talk.line_count() <= 2 and page.tools.is_empty(),
		"SEN-C-637: the customer's first line only (%d to come), a small triangle, no keys yet" % said_lines.size())
	_check(not store.log.has("pizza_talk") and not page.order.has("talk_ms") and page.ticket.patience == 1.0,
		"still talking: nothing sent, their patience not running")
	ms += 3000
	# SEN-C-673: a finger on the words as a phone sends it (its emulated mouse button and the touch): one line, not two.
	await _device_tap(talk.get_global_rect().get_center())
	await _frames(1)
	_check(talk.at == 1 and talk.line == said_lines[1] and keys_hidden and not store.log.has("pizza_talk") and page.ticket.patience == 1.0,
		"a finger on the words (touch and its emulated mouse): the next line only; 3 s of reading, the patience still full")
	var top: float = talk.position.y
	# A tap on the screen above the words (the bench pad's own input, as a finger's): the next line; a drag does not.
	var pad: Control = page._pad
	var spot: Vector2 = pad.get_global_transform_with_canvas().affine_inverse() * Vector2(page.size.x * 0.5, 200.0)
	for to: Vector2 in [spot + Vector2(0, 120), spot]:
		var down := InputEventScreenTouch.new()
		down.pressed = true
		down.position = spot
		pad._gui_input(down)
		var lift := InputEventScreenTouch.new()
		lift.position = to
		pad._gui_input(lift)
		await _frames(1)
		if to != spot: _check(talk.at == 1, "a drag on the screen leaves the line")
	_check(talk.at == 2 and talk.line == said_lines[2], "a tap on the screen brings the next")
	await _hear(page)
	_check(talk.is_last() and talk.line == said_lines.back() and not _find(talk, "More").visible
		and talk.keys.values().all(func(k): return k.is_visible_in_tree()) and is_equal_approx(talk.position.y, top),
		"taps on the screen through to the last line: the keys with it, the triangle gone, the card's top where it was")
	await _frames(2)
	_check(store.talks.size() == 1 and int(store.talks[0].at_ms) >= 3000 and int(page.order.talk_ms) == int(store.talks[0].at_ms),
		"SEN-C-637: the patience runs from the last line: that moment (%d ms after reaching the counter) to the server" % int(store.talks[0].at_ms))
	_check(page.step == "order" and talk != null and " ".join(talk.lines) == Talk.order_line(page.rules, page.order) and not " ".join(talk.lines).contains("Bake it")
		and str((_find(talk, "NameTag") as UiTagPill).text) == Talk.name_of(page.order) and talk.keys.has("okay") and talk.keys.has("what")
		and talk.keys.has("let_go") and page.tools.is_empty(),
		"standing at the counter the customer says the server's order (no bakes: the brick oven, SEN-C-483): Okay!, What?, Let customer go")
	_check(_find(page, "Preview") == null and _find(page, "OrderCard") == null and not _label_texts(page).has("Half & Half")
		and not _label_texts(page).has("Cheese + pepperoni") and page.steps_view.count == 6, "no picture or list of the order (GEN-002); six step dots")
	var head: Vector2 = page._station_point(page.HEAD)
	var chin: Vector2 = page._station_point(page.CHIN)
	_check(talk.position.y > head.y + 40.0 and is_equal_approx(talk.position.y, chin.y + page.Cards.TalkCard.TAIL)
		and talk.position.y < page.size.y * 0.5 and talk.get_global_rect().end.y <= page.size.y
		and is_equal_approx(talk.position.x + talk.tail_x, head.x),
		"SEN-C-694: the words right under the customer's face (the tail's tip under the chin), in the upper half, the tail up to their head")
	_check(page.customer.rig != null, "the customer is a rig with the order's look (no stand-in figure)")
	# SEN-C-480#6: a card of words is its own height from its first frame (the old order card stood a column high for one).
	var probe: Control = page.Cards.TalkCard.new("Ivy", Talk.order_line(page.rules, MOST_TRAYS), 336.0, [{"id": "okay", "text": "Okay!"}])
	page._hud.add_child(probe)
	var first_h: float = probe.size.y
	await _frames(3)
	_check(first_h > 80.0 and first_h < 300.0 and is_equal_approx(first_h, probe.size.y) and is_equal_approx(probe.get_node("Box").size.y, first_h),
		"the words' card is its fitted height on its first frame (%.0f, then %.0f)" % [first_h, probe.size.y])
	probe.free()
	_one_tap_each(page)
	# SEN-C-637: every line the customer can say (test_pizza_talk's spread of orders) wraps in two lines at most on the
	# narrowest card (a 360 wide screen: 336).
	var every: Array = TalkTest.every_line(page.rules)
	var wrap: Control = page.Cards.TalkCard.new("Ivy", "", 336.0, [])
	page._hud.add_child(wrap)
	var over: Array = []
	var most := 0
	for l: String in every:
		wrap.line = l
		most = maxi(most, wrap.line_count())
		if wrap.line_count() > 2: over.append(l)
	wrap.free()
	_check(every.size() > 1000 and over.is_empty() and most == 2,
		"SEN-C-637: each of %d lines in two lines at most on the narrowest card (over: %s)" % [every.size(), over.slice(0, 3)])
	# What?: said again plainly, sauce first (T-03); not a vague order: nothing sent.
	var sent_before := store.log.size()
	await page.ask_again()
	talk = page.talk
	_check(talk.lines == Talk.repeat_lines(page.rules, page.order) and talk.at == 0 and talk.line.ends_with("One half: tomato sauce, cheese and pepperoni.")
		and not talk.keys.has("what") and store.log.size() == sent_before, "What?: the order again a line at a time, sauce first; asked once; nothing sent")
	await page._take_order()
	_check(page.step == "order" and page.talk == talk and not talk.is_last(), "Okay! waits for the last line")
	await _hear(page)
	_check(talk.is_last() and talk.keys.okay.is_visible_in_tree() and store.talks.size() == 1, "What?'s last line: the keys; the patience kept from before")
	# Let customer go from their words: asked; Cancel leaves them talking.
	page._talk_key("let_go")
	await _frames(2)
	var ask0 := _find(page, "AskCard")
	_check(ask0 != null and str(_find(ask0, "Question").text) == "Let this customer go?", "Let customer go from the counter asks first")
	ask0.answered.emit(false)
	await _frames(2)
	_check(page.step == "order" and is_instance_valid(talk) and talk.visible and not page.paused and page._modal == null,
		"Cancel: the customer still talking, not paused")
	# C: taking the order (SEN-C-481): an empty board, the dough in its bowl, nothing in hand, no key at the foot but Bake.
	await page._take_order()
	await _frames(3)
	_check(page.step == "top" and page._tray_list.size() == 5 and page.tool.is_empty() and page.ticket.number == "01" and page.talk == null
		and page.work.dough == "ball" and page.bowl.visible and page.bowl.full and not page._dough.get_node("Dough").visible
		and _find(page, "Bin") == null and _find(page, "Undo") == null,
		"Okay!: the words into the ticket, a level-2 bench's five trays, nothing in hand, the dough a ball in its bowl, the board empty; SEN-C-694: no bin, no Undo")
	page.show_receipt()
	await _frames(2)
	var receipt := _find(page, "Receipt")
	_check(receipt != null and receipt.said() == [Talk.order_line(page.rules, page.order), Talk.repeat_line(page.rules, page.order)]
		and str(_find(receipt, "Who").text) == Talk.name_of(page.order), "the ticket: what the customer said and What?'s answer, nothing else")
	receipt.tapped.emit()
	await _frames(2)
	_check(page._modal == null, "a tap puts the ticket away")
	_check(page.tools.keys() == ["bake"] and page.tools.bake.disabled and not page.tools.bake.recommended,
		"no sauce or topping key at the foot: only Bake, closed until the dough is rolled out with something on it")
	# C2: the dough first (GEN-003): nothing goes on a ball; dropped off the board it goes back; on the board it is rolled.
	page.pick_tool("topping", "pepperoni")
	_tap(page, 0.0, 0.0)
	var pep_tray: Control = page._trays.get_child(page._tray_list.find({"kind": "topping", "id": "pepperoni"}))
	await _finger(pep_tray, pep_tray.get_global_rect().get_center(), _at(page, 0.2, 0.1))
	_check(page.work.pieces.is_empty() and page.work.actions.is_empty(), "before the dough is out nothing goes on: a tap or a tray's drag puts nothing down")
	await _finger(page.bowl, page.bowl.get_global_rect().get_center(), page.bowl.get_global_rect().get_center() + Vector2(-20, -40))
	_check(page.work.dough == "ball" and page.bowl.full, "the dough let go off the board goes back into its bowl")
	await _finger(page.bowl, page.bowl.get_global_rect().get_center(), _at(page, 0.1, -0.1))
	_check(page.work.dough == "board" and not page.bowl.full and page._dough.get_node("Dough").visible
		and is_equal_approx(page._dough.dough_scale(), page.Dough.BALL_SCALE), "dragged onto the board: a ball of dough on it, the bowl empty")
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.3, 0.0))
	page.bench_drag(_at(page, 0.3, 0.0))
	page.bench_release(_at(page, 0.3, 0.0))
	_check(page.work.actions.is_empty() and page.work.dough == "board" and page.work.rolled > 0.1 and page.work.rolled < 1.0
		and page._dough.dough_scale() > page.Dough.BALL_SCALE and page.tools.bake.disabled,
		"a rub before it is out rolls the dough, painting nothing (part way: it has grown)")
	_rub(page)
	_check(page.work.dough == "flat" and is_equal_approx(page._dough.dough_scale(), 1.0) and page.work.actions.is_empty() and page._dough.position == Vector2.ZERO,
		"rubbed a few more times it is rolled out flat; rubbing on does not carry it off")
	# D: the paint follows the finger (GEN-004); what is drawn is what is scored.
	page.bench_press(_at(page, -0.8, 0.3))
	for k in range(1, 9): page.bench_drag(_at(page, -0.8 + 0.2 * k, 0.3))
	page.bench_release(_at(page, 0.8, 0.3))
	var drawn_mask: Image = page._dough.mask_image("sauce1")
	var raster: PackedFloat32Array = page.work.sauce_raster(1)
	var same_mask := drawn_mask != null and drawn_mask.get_width() == Shop.RASTER
	var under_line := 0
	for i in Shop.RASTER * Shop.RASTER:
		if not same_mask: break
		var px := drawn_mask.get_pixel(i % Shop.RASTER, i / Shop.RASTER)
		if absi(int(round(px.r * 255.0)) - int(clampf(raster[i], 0.0, 1.0) * 255.0)) > 1: same_mask = false
		if raster[i] >= 0.5 and absf(px.g - 1.0) > 0.01: same_mask = false
		if raster[i] >= 0.5: under_line += 1
	_check(same_mask and under_line > 0, "one stroke across: the drawn sauce is the scored samples, streaked along the stroke")
	var line_grid: Array = page.work.sauce_grid()
	_check(line_grid.count(0) > 18 and line_grid.count(1) > 0, "a stroke covers only where it went: no swirl, nothing filled in")
	_take_back(page)
	_check(page.work.actions.is_empty(), "the stroke taken back")
	_brush(page, "")
	page.pick_tool("cheese", "mozzarella")
	_check(page._dough.divider and not "dim_halves" in page._dough and page._trays.get_children().all(func(t): return not "badge" in t),
		"a half and half order: the divider only; no half dimmed and no badge over any tray (GEN-007, GEN-009)")
	await _frames(12)
	var cheese_tray: Control = page._trays.get_child(page._tray_list.find({"kind": "cheese", "id": "mozzarella"}))
	_check(cheese_tray.picked_now and cheese_tray.lift > 0.9 and page._trays.get_children().filter(func(t): return t.picked_now).size() == 1,
		"the cheese in hand is lifted out of its tray, the only one")
	page._tray_tapped({"kind": "cheese", "id": "mozzarella"})
	_check(page.tool.is_empty() and not cheese_tray.picked_now, "a second tap puts it back")
	page._tray_tapped({"kind": "cheese", "id": "mozzarella"})
	_brush(page, "L")
	page.pick_tool("topping", "pepperoni")
	# Close together, as fast fingers put them: every tap is a piece (T-01).
	for k in 5: _tap(page, -0.55, -0.3 + k * 0.08)
	_check(page.work.count("pepperoni") == 5 and page.work.count("pepperoni", "L") == 5 and page.tools.bake.disabled == false
		and not page.tools.bake.recommended, "five taps close together are five pepperoni; Bake open, nothing marked ready")
	_tap(page, 0.5, 0.3)
	_check(page.work.count("pepperoni") == 6 and page.work.count("pepperoni", "R") == 1, "one on the other half is just one more piece there")
	_take_back(page)
	_check(page.work.pieces.size() == 5, "taken back")
	var grid: Array = page.work.sauce_grid()
	var cheese: Array = page.work.cheese_grid()
	# E: leaving mid-pizza keeps the order and the pizza; continuing gives it back.
	page.leave()
	await _frames(3)
	_check(FileAccess.file_exists(DIR.path_join(PARCEL + ".json")), "Leave shop keeps the pizza on the device")
	# F: back while the save cannot be read (V-1575): the empty counter, the kept pizza untouched; the bell reads first.
	store.lose = "read"
	page = await _open(store)
	_check(page.step == "counter" and page.need_sync and FileAccess.file_exists(DIR.path_join(PARCEL + ".json")) and store.calls == 1,
		"an offline entry keeps the pizza on the device")
	await page.open_shop()
	await _frames(3)
	var resume := _find(page, "ResumeCard")
	_check(resume != null and int(page.order.id) == 1 and store.calls == 1,
		"back online, Open shop reads the save: the order waiting, Continue or Let customer go, nothing opened")
	resume.continue_pressed.emit()
	await _frames(4)
	_check(page.step == "top" and page.work.sauce_grid() == grid and page.work.cheese_grid() == cheese and page.work.pieces.size() == 5
		and store.calls == 1, "Continue: the same pizza on the bench, no second call")
	# G: the brick oven (SEN-C-483): no Bake or confirm button; up the peel to push it in.
	_check(page.ticket.mood == "happy" and page.ticket.patience > 0.0 and page.ticket.patience <= 1.0,
		"the ticket: the customer's face, happy, the patience ring running (SEN-Q-768)")
	page._tool_pressed("bake")
	await _frames(3)
	_check(page.step == "bake" and page.topped >= 0 and page.tools.is_empty() and not page.in_oven() and page.heat.visible
		and page.hint.visible and page.hint.kind == "up" and is_equal_approx(page.heat.width, 0.1),
		"to the oven: the pizza on the peel at the mouth, no buttons, an arrow up the peel, the gauge's green this oven's ±10%")
	# G2: the system Back is the pause key (V-1580): the router asks the page first and the page stays; Back again resumes.
	var router := root.get_node(^"AppRouter")
	router._stack.append(page)
	router.handle_back()
	_check(page.is_inside_tree() and router.top_instance() == page and _find(page, "PauseLayer") != null and page.paused,
		"Back keeps the page and opens the pause layer")
	router.handle_back()
	_check(page.is_inside_tree() and router.top_instance() == page and not page.paused, "Back on the pause layer resumes")
	router._stack.erase(page)
	# G3: leaving at the oven, then Continue (V-1580): the pizza back at the oven's mouth, not baked yet.
	page.open_pause()
	page.leave()
	await _frames(3)
	page = await _open(store)
	resume = _find(page, "ResumeCard")
	_check(resume != null and int(page.order.id) == 1, "back at the oven's order: Continue or Let customer go")
	resume.continue_pressed.emit()
	await _frames(4)
	_check(page.step == "bake" and page._dough != null and page._dough.is_inside_tree() and page.bake.is_empty() and not page.in_oven(),
		"Continue at the oven: the pizza on the peel, not in yet")
	var small: float = page._dough.get_global_transform_with_canvas().get_scale().x
	# V-1768: under the oven's shortest time (3 s) a pull down does nothing, and the pause (or the background) puts the
	# pizza back on the peel unbaked: the server takes no shorter bake.
	page.push_in()
	ms += 1000
	await _frames(2)
	var words_before := _label_texts(page)
	page.last_buzz = 0
	_pull(page, _round(page, -90.0, 1.4))
	_check(page.in_oven() and not page.can_pull() and page.bake.is_empty(), "1 s in: a pull down the peel does nothing, the pizza stays in")
	await _frames(2)
	var shook: bool = page._dough_tween != null and page._dough_tween.is_running() and absf(page._dough.position.x) > 0.5
	_check(shook and page.last_buzz == page.NOT_YET_BUZZ_MS and _label_texts(page) == words_before and not page._title_bubble.visible,
		"C-499: too soon, the pizza shakes on the peel with a short buzz; no words")
	await _wait(0.4)
	_check(page._dough.position == Vector2.ZERO and page.in_oven(), "and settles back where it was, still in")
	page.open_pause()
	await _wait(0.5)
	_check(page.step == "bake" and not page.in_oven() and page.bake.is_empty() and page._fire == null and page._dough.finish == "raw"
		and page._dough.sectors.is_empty() and page._oven_zoom == 1.0 and page.hint.kind == "up",
		"paused 1 s in: back on the peel at the mouth, unbaked, the view out again, the arrow up")
	page.resume_play()
	await _frames(2)
	page.push_in()
	await _wait(0.5)
	var fire: Node2D = page._fire
	_check(page.in_oven() and fire != null and fire.get_parent() == page._dough.get_parent() and is_equal_approx(fire.side, 0.0)
		and page.hint.kind == "turn" and page._dough.get_global_transform_with_canvas().get_scale().x > small * 1.2,
		"pushed in: the fire on this oven's side (the right), the view closed in on the oven floor, a circle to turn it")
	var oven_in: int = page.oven_run.in_ms
	page.push_in()
	_check(page.oven_run.in_ms == oven_in and oven_in >= page.topped, "pushing again does nothing; in after the toppings")
	# Circling the pizza turns it on the peel, at most half a turn a second.
	await _circle(page, 120.0, 1000)
	await _frames(2)
	_check(page.oven_run.turn > 100.0 and page.oven_run.turn <= 181.0 and not page.oven_run.turns.is_empty()
		and is_equal_approx(page._dough.rotation, -deg_to_rad(page.oven_run.turn)), "a circle round the pizza turns it with the finger")
	var sectors: Array = page._dough.sectors
	_check(sectors.size() == 8 and float(sectors.max()) > float(sectors.min()) and page.heat.level > 0.0,
		"each sector browns by itself (the fire side faster); the gauge is the whole pizza's average")
	# A flare at 3 s: the fire flares, the screen flashes.
	await _circle(page, 360.0, 2000)
	await _frames(2)
	var since: int = page.oven_run.since(page.now_rel())
	_check(since >= 3000 and since < 5000 and fire.flare and page._flash.color.a > 0.0, "the oven's flare at 3 s: the fire up, a flash")
	# A swipe down from the middle of the pizza, or one that turned it, is not a pull.
	_pull(page, _round(page, 0.0, 0.0))
	_check(page.in_oven(), "a swipe down from the pizza's middle is not a pull")
	page.bench_press(_round(page, -60.0, 1.4))
	page.bench_drag(_round(page, -120.0, 1.4))
	page._oven_swipe_down(_round(page, -60.0, 1.4))
	page.bench_release(_round(page, -120.0, 1.4))
	_check(page.in_oven(), "a press that turned the pizza is not a pull")
	var guard := 0
	while page.heat.zone(page.heat.level) == "raw" and guard < 40:
		await _circle(page, 90.0, 500)
		guard += 1
	await _frames(2)
	_check(page.heat.zone(page.heat.level) == "right" and page.hint.kind == "down", "in the green: an arrow down the peel")
	_pull(page, _round(page, -90.0, 1.4))
	_check(not page.in_oven() and page.baked() and page.step == "bake" and page._dough.finish == "right" and page._fire == null,
		"a pull down from below the pizza: out, the pizza just right")
	var bake_rec: Dictionary = page.bake.duplicate(true)
	var mine := Shop.bake_model(page.rules.oven, page.order.oven, bake_rec.turns, int(bake_rec.out_ms) - int(bake_rec.in_ms))
	_check(int(mine.points) >= 18, "turned all along: the record bakes to %d of 20 by the server's model" % int(mine.points))
	page.push_in()
	_check(not page.in_oven() and page.bake == bake_rec, "once out it does not go in again")
	await _wait(0.8)
	await _frames(2)
	_check(page.step == "cut" and page._oven_zoom == 1.0, "straight on to the cutting board")
	var bake_out := int(page.bake.out_ms)
	# H0: the cutting board (C-440).
	var goal: Control = page.goal
	_check(page.step == "cut" and page._station_name == "cut" and page._dough.is_inside_tree() and goal != null
		and str(_find(goal, "Title").text) == "0 slices" and _find(goal, "EachSide") == null and not _label_texts(goal).any(func(t): return t.contains("6"))
		and page.tools.has("box_it") and page.tools.box_it.disabled and not page.tools.box_it.recommended,
		"Slice: the cutting board, 0 slices and nothing of the order's 6 (T-05), Box it up not yet")
	_check(page._dough.cut_guides.is_empty() and page._dough.cuts.is_empty(), "no guide lines drawn")
	page._tool_refused("box_it")
	_check(page.step == "cut", "Box it up before a cut: stays (Slice it first.)")
	page.bench_press(_at(page, 0.0, 0.2))
	page.bench_drag(_at(page, 0.0, -0.6))
	page.bench_release(_at(page, 0.0, -1.3))
	_swipe(page, 0.0, 0.6)
	_check(page.cuts.is_empty(), "a swipe begun on the pizza, or wide of its middle, is no cut")
	_swipe(page, 93.0)
	_swipe(page, 26.0, 0.1)
	_check(page.cuts == [90.0, 30.0] and goal.text() == "4 slices" and not page.tools.box_it.disabled and page.tools.box_it.recommended,
		"two cuts, snapped onto the order's lines: 4 slices, Box it up")
	_swipe(page, 91.0)
	_check(page.cuts.size() == 2, "the same line again is no new cut")
	_swipe(page, 150.0)
	_check(page.cuts.size() == 3 and goal.text() == "6 slices" and page.tools.box_it.recommended, "the third cut: 6 slices")
	_swipe(page, 0.0)
	_check(goal.text() == "8 slices" and page.tools.box_it.recommended, "a cut past the order: 8 slices, nothing said")
	_take_back(page)
	_check(page.cuts == [90.0, 30.0, 150.0] and goal.text() == "6 slices", "the last cut taken back")
	# H0b (C-482, GEN-012): a cut is one straight line from where the swipe began to where it ended, whatever the path.
	var to_screen: Transform2D = page._trail.get_global_transform_with_canvas()
	var zig := [_at(page, -1.3, 0.0), _at(page, -0.7, 0.6), _at(page, -0.3, -0.6), _at(page, 0.2, 0.7), _at(page, 0.6, -0.5)]
	page.bench_press(zig[0])
	for at in zig.slice(1): page.bench_drag(at)
	var mid: Array = page._trail.ends.duplicate()
	var start: Vector2 = page._dough.from_dough(page.dough_point(zig[0]))
	var finger: Vector2 = page._dough.from_dough(page.dough_point(zig[4]))
	var to_dough: Transform2D = page._dough.get_global_transform_with_canvas().affine_inverse() * to_screen
	var straight := mid.size() == 2
	for e in mid:
		var p: Vector2 = to_dough * e
		straight = straight and absf((finger - start).normalized().cross(p - start)) < 0.5 and p.length() <= page._dough.radius * 0.99
	_check(page._trail.visible and straight and not page._trail.cut, "mid zigzag: one straight line from the press to the finger, on the pizza, not a cut yet")
	page.bench_drag(_at(page, 1.3, 0.0))
	var aimed: Array = page._trail.ends.duplicate()
	var drawn: Array = page._dough.cut_ends(0.0).map(func(e): return page._dough.get_global_transform_with_canvas() * e)
	var same := aimed.size() == 2
	for e in aimed: same = same and ((to_screen * e).distance_to(drawn[0]) < 0.5 or (to_screen * e).distance_to(drawn[1]) < 0.5)
	_check(page._trail.cut and same, "ended off the far side: the preview is the cut across the pizza where it will be drawn")
	page.bench_release(_at(page, 1.3, 0.0))
	_check(page.cuts == [90.0, 30.0, 150.0, 0.0] and goal.text() == "8 slices" and page._dough.cuts.size() == 4,
		"let go: the zigzag is one straight cut, the one previewed, drawn and counted (8 slices)")
	_take_back(page)
	_path(page, [_at(page, -1.3, 0.3), _at(page, -0.4, 0.9), _at(page, 0.4, 0.9), _at(page, 0.5, 0.2)])
	_check(page.cuts == [90.0, 30.0, 150.0] and not page._trail.cut, "a curve ending on the pizza: no cut")
	_check(Shop.clip_to(Vector2(-2, 0), Vector2(2, 0), 1.0) == [Vector2(-1, 0), Vector2(1, 0)]
		and Shop.clip_to(Vector2(-2, 1.5), Vector2(2, 1.5), 1.0).is_empty() and Shop.clip_to(Vector2(0, 0), Vector2(0, 0), 1.0).is_empty(),
		"a line not yet a cut is clipped to the pizza")
	# H1: the box (C-440; C-482, GEN-005): the pizza by the open box, no Seal the box; a drop beside the box and a tap
	# leave it out; leaving and continuing; dragged into the box it is packed and the lid closes by itself.
	page._tool_pressed("box_it")
	await _frames(3)
	var card: Control = page.box_card
	var rest: Vector2 = page._dough.position
	_check(page.step == "box" and page._station_name == "pack" and page.sliced >= bake_out and card != null and card.visible
		and str(_find(card, "Slices").text) == "6 slices" and _find(card, "Ready") == null and page.tools.is_empty()
		and page._dough.cuts.size() == 3 and rest.length() > page.PACK_REACH * page.DOUGH_R
		and not _label_texts(page).has("Seal the box"), "Box it up: the pizza out of the box, 6 slices, no Seal the box")
	_path(page, [_at(page, 0.0, 0.0), _box_middle(page) + Vector2(page.size.x * 0.45, 0)])
	await _wait(0.3)
	_check(not page.sealed and page.step == "box" and page._dough.position.distance_to(rest) < 0.5 and page._dough.is_inside_tree()
		and page.boxed == -1, "dropped beside the box: not packed, the pizza back where it was")
	_path(page, [_at(page, 0.0, 0.0), _at(page, 0.0, 0.0)])
	_check(not page.sealed and page._dough.position.distance_to(rest) < 0.5, "a tap on the pizza: not packed")
	page.open_pause()
	page.leave()
	await _frames(3)
	page = await _open(store)
	resume = _find(page, "ResumeCard")
	resume.continue_pressed.emit()
	await _frames(4)
	_check(page.step == "box" and not page.sealed and page.cuts == [90.0, 30.0, 150.0] and page.bake == bake_rec and page._dough.is_inside_tree()
		and page._dough.position.distance_to(rest) < 0.5 and page._dough.finish == "right" and page._dough.sectors.size() == 8,
		"leaving at the box and Continue: the pizza by the open box, the cuts and the bake kept")
	page.open_pause()
	page.ask_restart()
	await _frames(2)
	(_find(page, "AskCard") as Node).answered.emit(false)
	await _frames(2)
	_check(page.paused and _find(page, "PauseLayer") != null and page.step == "box", "Start over, Cancel: back on the pause layer, the box as it was")
	page.bench_press(_at(page, 0.0, 0.0))
	page.bench_drag(_box_middle(page))
	page.bench_release(_box_middle(page))
	_check(not page.sealed, "paused: the pizza is not taken up")
	page.resume_play()
	await _frames(2)
	# C-499 (K7): carried over the open lid the pizza is drawn over it.
	var lid_open: AnimatedSprite2D = page._lid()
	page.bench_press(_at(page, 0.0, 0.0))
	page.bench_drag(lid_open.get_global_transform_with_canvas().origin)
	_check(page._carry == "pizza" and page._dough.z_index > lid_open.z_index and page._dough.z_as_relative
		and page._dough.get_parent().z_index == lid_open.z_index, "carried over the open lid, the pizza is drawn over it")
	# C-506: up over the box's top where the slices card stands, the card is out of its way; back with the pizza.
	page.bench_drag(page.box_card.get_global_rect().get_center())
	_check(page._carry == "pizza" and not page.box_card.visible and not page._drag_arrow.visible,
		"carried over the box's top: the slices card out of the pizza's way")
	page.bench_release(page._dough.get_global_transform_with_canvas().origin + Vector2(page.size.x, 0))
	await _wait(0.3)
	_check(page._carry == "" and page.box_card.visible and not page.sealed, "let go off the box: the pizza back, the slices card back")
	await _finger(page._pad, _at(page, 0.0, 0.0), _box_middle(page))
	_check(page.sealed and page.boxed >= page.sliced and page.tools.is_empty() and not page.box_card.visible
		and not page._drag_arrow.visible, "dragged into the box: packed and sealed, nothing more to do here")
	await _wait(0.6)
	var lid: AnimatedSprite2D = page._lid()
	_check(lid != null and lid.frame == lid.sprite_frames.get_frame_count(&"close") - 1 and page._dough.position == Vector2.ZERO
		and page._dough.z_index == lid.z_index, "the lid closed by itself over the pizza in the box (the pizza under it again)")
	await _wait(0.8)
	await _frames(2)
	# H: the hand-over (C-482, GEN-006): no Hand it over; a drop off the customer puts the box back; dragged to them it is
	# handed over, once.
	_check(page.step == "serve" and page.tools.is_empty() and not _label_texts(page).has("Hand it over") and page._drag_arrow.visible,
		"a second after packing: the counter, the box, no Hand it over, the arrow to the customer")
	var box_rest: Vector2 = page._box.position
	_path(page, [_counter_box(page), _counter_box(page) + Vector2(page.size.x * 0.4, 0)])
	await _wait(0.3)
	_check(store.served.is_empty() and page.pending.is_empty() and page._box.position.distance_to(box_rest) < 0.5 and page.step == "serve",
		"dropped off the customer: nothing sent, the box back on the counter")
	ms += 10000
	await _finger(page._pad, _counter_box(page), page._customer_rect().get_center())
	_path(page, [_counter_box(page), page._customer_rect().get_center()])
	page.hand_over()
	await _frames(4)
	_check(store.served.size() == 1, "dragged to the customer: one pizza_serve, a second drag and drop does nothing")
	var sub: Dictionary = store.served[0] if not store.served.is_empty() else {}
	var sent_bake: Dictionary = sub.get("bake", {})
	_check(sub.get("sauce", []) == grid and sub.get("cheese", []) == cheese and Array(sub.get("toppings", [])).size() == 5
		and Array(sub.get("toppings", [])).all(func(p): return p[0] == "pepperoni" and float(p[1]) < 0.0),
		"the submission is the pizza made: the same grids, five pepperoni on the left")
	var t0 := 0
	var a0 := 0.0
	var takes: bool = not sub.has("bakes") and sent_bake == bake_rec and int(sent_bake.out_ms) - int(sent_bake.in_ms) >= 3000 \
		and Array(sent_bake.turns).size() <= 300
	for p in sent_bake.get("turns", []):
		takes = takes and int(p[0]) > t0 and int(p[0]) <= int(sent_bake.out_ms) - int(sent_bake.in_ms) and absf(float(p[1]) - a0) <= 0.27 * (int(p[0]) - t0) + 1.0
		t0 = int(p[0])
		a0 = float(p[1])
	_check(takes and int(sub.t.topped) <= int(sent_bake.in_ms) and int(sent_bake.out_ms) <= int(sub.t.served),
		"the bake as the server takes it: in after topping, 3 s or more in, the turns in order and under 270°/s, out before serving")
	_check(sub.get("cuts", []) == [90.0, 30.0, 150.0] and sub.get("box", {}) == {"slices": 6, "sealed": true}
		and int(sent_bake.out_ms) <= int(sub.t.sliced) and int(sub.t.sliced) <= int(sub.t.boxed) and int(sub.t.boxed) <= int(sub.t.served),
		"the cuts and the sealed box of 6 go too, sliced and boxed in order between the bake and the serve")
	# SEN-C-480: the verdict first, then the result card.
	_check(page.step == "result" and _find(page, "ResultCard") == null and page.talk != null and Talk.LINES.perfect.has(page.talk.lines)
		and page.talk.line == page.talk.lines[0] and page.talk.keys.is_empty(), "handed over: the customer says what they think first, a line at a time, no result card yet")
	page.talk.tap()
	await _frames(1)
	_check(page.talk.is_last() and _find(page, "ResultCard") == null, "a tap: their next line, still no result card")
	await _until(func(): return _find(page, "ResultCard") != null)
	await _frames(2)
	card = _find(page, "ResultCard") as Control
	_check(page.talk != null and (not page.talk.visible or page.talk.get_global_rect().end.y <= float(page._modal.get_meta("sheet_top")) - 4.0),
		"then the result card, the customer's words over it")
	_check(page.step == "result" and card != null and str(_find(card, "Tier").text) == "Perfect!"
		and str(_find(card, "Coins").text) == "+26" and _find(card, "Item") == null and _find(card, "Energy") == null and int(store.farm.coins) == 130,
		"the result card shows the server's grade and coins; no item, no Energy back (SEN-Q-762)")
	_check(_find(card, "Dish") != null and str(_find(card, "Dish").text) == "Cheeseless Margherita / Pepperoni",
		"the result card names the pizza (the order's name)")
	_check(card.find_children("*", "UiCommandButton", true, false).is_empty() and page.tools.is_empty(),
		"no Next customer or Done: the shift goes on by itself")
	_check(_find(card, "Parts") == null, "no part marks: what was off is in the customer's words (SEN-C-480)")
	var tip_row := _find(card, "Tip")
	var mood_face := _find(tip_row, "Mood") if tip_row != null else null
	_check(tip_row != null and _label_texts(tip_row) == ["Tip +4"] and mood_face != null and mood_face.mood == "happy",
		"SEN-Q-768: happy at the hand-over, perfect: Tip +4 beside the coins with the happy face")
	var slow: Dictionary = store.farm.pizza.last.duplicate(true)
	slow.coins = 26
	slow.tip = 0
	slow.mood = "angry"
	var slow_card: Control = page.Cards.ResultCard.new(360.0, slow)
	_check(_label_texts(_find(slow_card, "Tip")) == ["Tip +0"] and _find(slow_card, "Mood").mood == "angry" and str(_find(slow_card, "Coins").text) == "+26",
		"too slow: the same coins, Tip +0 with the angry face")
	slow_card.free()
	# SEN-Q-741: the server's coins include the tip; the card shows the tip as its own item and the coins without it.
	var tipped: Dictionary = store.farm.pizza.last.duplicate(true)
	tipped.coins = 36
	tipped.tip = 10
	var tip_card: Control = page.Cards.ResultCard.new(360.0, tipped)
	var tip_item := _find(tip_card, "Tip")
	var tip_lines: Array = tip_item.find_children("*", "Label", true, false).map(func(l): return l.text) if tip_item != null else []
	_check(str(_find(tip_card, "Coins").text) == "+26" and tip_lines == ["Tip +10"] and tip_item.get_parent() == _find(tip_card, "Gains"),
		"a tip: Tip +10 its own item beside the coins, the coins +26 without it")
	tip_card.free()
	_check(page._coins.visible and not page.ticket.visible and not FileAccess.file_exists(DIR.path_join(PARCEL + ".json")),
		"the coins capsule in the ticket's place; nothing kept on the device")
	# I: the shift goes on by itself: the customer walks out after the result, and next_gap_s after they are out of the
	# door the shift's #2 walks in (in the save already: nothing sent, no Energy).
	var sends := store.log.size()
	var gone_at := [0]
	page.customer.departed.connect(func(): gone_at[0] = Time.get_ticks_msec(), CONNECT_ONE_SHOT)
	_check(await _until(func(): return gone_at[0] > 0) and page.customer.rig == null, "after the result the customer walks out")
	# SEN-C-504: on the server's clock #2 reached the counter 1.5 s after the hand-over; the verdict, the result card and
	# the walk out and in take 8 s more before they say their order (C-486's 7.2–8.1 s).
	ms += 9500
	var in_at := [0]
	await _until(func():
		if in_at[0] == 0 and int(page.order.get("id", 0)) == 2: in_at[0] = Time.get_ticks_msec()
		return in_at[0] > 0)
	_check(in_at[0] - gone_at[0] >= int(page.next_gap_s * 1000) - 20 and _find(page, "ResultCard") == null and page.talk == null,
		"the next walks in only the pause after the last is out of the door (%d ms), the result card and the verdict gone" % (in_at[0] - gone_at[0]))
	await _frames(1)
	_check(page.step == "order" and page.talk == null and page.ticket.patience == 1.0, "SEN-C-504: walking in, their patience full")
	await _until(func(): return page.step == "order" and page.talk != null)
	await _frames(1)
	_check(store.log.slice(sends).is_empty() and page.ticket.patience == 1.0, "SEN-C-637: #2 talking: nothing sent yet, patience full")
	await _hear(page)
	await _frames(1)
	_check(store.log.slice(sends) == ["pizza_talk"] and store.calls == 1 and page.energy_now().value == 60 and int(page.order.no) == 2
		and page.talk != null and page.talk.keys.has("okay"), "#2 at the counter, saying their order: only when they started ordering sent, no Energy")
	_check(store.talks.back() == {"type": "pizza_talk", "order_id": 2, "at_ms": 8000, "first_ms": 8000} and int(store.farm.pizza.order.talk_ms) == 8000
		and int(page.order.talk_ms) == 8000 and page.ticket.patience == 1.0 and page.ticket.mood == "happy"
		and not FileAccess.file_exists(DIR.path_join(PARCEL + ".talk.json")),
		"SEN-C-504: #2 starts ordering 8 s after reaching the counter: the server has that moment, their patience full then")
	ms += 60500
	await _frames(1)
	_check(page.ticket.patience == 0.5 and page.ticket.mood == "happy",
		"60.5 s after they started ordering: half the patience (121 s) gone, still happy, as the server reckons it")
	ms += 1
	await _frames(1)
	_check(page.ticket.mood == "calm" and Shop.mood_of(Shop.rules(), store.farm.pizza.order, ms - int(store.farm.pizza.order.at)) == "calm",
		"a moment later calm, on the page as on the server")
	_check(page.ticket.number == "" and page.Art.number(page.order) == "02", "the order's number is its place in the shift: 02")
	_check(page.Art.number({"id": 41, "no": 3}) == "03" and page.Art.number({"id": 7}) == "07" and page.Art.number({"id": 123}) == "123",
		"an order from before the shifts keeps its own number")
	# J: letting the customer go.
	page.open_pause()
	page.ask_let_go(true)
	await _frames(2)
	var ask := _find(page, "AskCard")
	_check(ask != null and str(_find(ask, "Question").text) == "Let this customer go?" and _find(ask, "Detail") == null,
		"Let customer go asks first, PM's line only (C-439#15)")
	ask.answered.emit(false)
	await _frames(3)
	_check(_find(page, "PauseLayer") != null and page.paused, "Cancel goes back to the pause layer")
	page.resume_play()
	await _frames(2)
	var energy_before: int = page.energy_now().value
	await page._let_go()
	_check(page.step == "next" and page.talk == null and page.tools.is_empty(), "Let customer go: the customer walks out, nothing to press")
	# SEN-C-504: #3 starts ordering 3.5 s after reaching the counter (walking out and in, C-486's 3.5 s); that moment
	# is lost on the way to the server: kept on the device, their patience runs from it all the same.
	ms += 5000
	store.lose = "drop"
	var talked_before := store.talks.size()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _hear(page)
	await _frames(1)
	_check(store.talks.size() == talked_before and not store.farm.pizza.order.has("talk_ms") and int(page.order.talk_ms) == 3500
		and FileAccess.file_exists(DIR.path_join(PARCEL + ".talk.json")) and page.ticket.patience == 1.0,
		"SEN-C-504: #3's moment lost on the way: kept on the device, their patience full from then")
	_check(store.log.has("pizza_drop") and page.energy_now().value == energy_before and page.step == "order" and int(page.order.no) == 3
		and page.talk != null and not page._asked(), "Let customer go: no Energy back (SEN-Q-763), the shift's #3 walks in and talks")
	# J1 (SEN-C-481, T-01 / GEN-009): every piece put down counts once, every one taken off once, by its half.
	await page._take_order()
	await _frames(3)
	_ready_dough(page)
	page.pick_tool("topping", "pineapple")
	for k in 8: _tap(page, -0.5 + 0.07 * (k % 4), -0.4 + 0.07 * (k / 4))
	page.pick_tool("season", "herbs")
	for k in 4: _tap(page, 0.45 + 0.05 * k, 0.4)
	_check(page.work.count("pineapple") == 8 and page.work.count("herbs") == 4 and Shop.submission(page.work, 0, {}, 0).toppings.size() == 8
		and Shop.submission(page.work, 0, {}, 0).season.size() == 4, "8 pineapple taps are 8 pineapple, 4 herb pinches 4 herbs, as sent")
	var first_pine: Dictionary = page.work.pieces.filter(func(p): return p.id == "pineapple")[0]
	var off_from := _at(page, float(first_pine.x), float(first_pine.y))
	page.bench_press(off_from)
	page.bench_drag(off_from + Vector2(0, 30))
	page.bench_drag(_at(page, -1.6, 0.0))
	page.bench_release(_at(page, -1.6, 0.0))
	_check(page.work.count("pineapple") == 7 and page.work.count("pineapple", "L") == 7 and page.work.count("pineapple", "R") == 0
		and page.work.count("herbs") == 4, "one pineapple dragged off the pizza: 7, the left half one fewer, the herbs as they were")
	# J1b (SEN-C-481; C-499; SEN-C-694): held still with something in hand the piece goes down (a slow tap); with nothing
	# in hand neither a hold nor a drag takes the pizza up (there is no bin); Start over from the pause layer starts the
	# order again from a new ball.
	var sends_before := store.log.size()
	var energy_now: int = page.energy_now().value
	page.pick_tool("topping", "pineapple")
	page.bench_press(_at(page, 0.2, 0.2))
	await _wait(0.7)
	await _frames(2)
	_check(page._dough.position == Vector2.ZERO and is_equal_approx(page._dough.scale.x, 1.0), "held 0.7 s on the pizza with pineapple in hand: the pizza stays down")
	page.bench_release(_at(page, 0.2, 0.2))
	_check(page.work.count("pineapple") == 8, "let go: the pineapple goes down, as a tap")
	_take_back(page)
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, 0.0, 0.0))
	await _wait(0.7)
	await _frames(2)
	_check(page._dough.position == Vector2.ZERO and page.work.actions.back().k == "sauce", "held with sauce in hand: the pizza stays down, the dab is sauce")
	page.bench_release(_at(page, 0.0, 0.0))
	_take_back(page)
	page._tray_tapped({"kind": "sauce", "id": "tomato"})
	var before_hold: int = page.work.actions.size()
	page.bench_press(_at(page, 0.0, 0.0))
	await _wait(0.7)
	await _frames(2)
	_check(page.tool.is_empty() and page._dough.position == Vector2.ZERO and is_equal_approx(page._dough.scale.x, 1.0)
		and page.work.actions.size() == before_hold and page.work.count("pineapple") == 7,
		"SEN-C-694: held still on the pizza with nothing in hand: nothing happens, the pizza stays down")
	page.bench_drag(_at(page, 0.0, 0.0) + Vector2(10, 40))
	page.bench_drag(_at(page, 0.0, 0.0) + Vector2(-60, 160))
	_check(page._dough.position == Vector2.ZERO and is_equal_approx(page._dough.scale.x, 1.0), "nothing in hand: a drag on the pizza does not take it up")
	page.bench_release(_at(page, 0.0, 0.0) + Vector2(-60, 160))
	await _wait(0.3)
	_check(page._dough.position == Vector2.ZERO and page.work.count("pineapple") == 7 and page.work.actions.size() == before_hold,
		"let go: the pizza as it was")
	var order_id := int(page.order.id)
	page.open_pause()
	page.ask_restart()
	await _frames(2)
	(_find(page, "AskCard") as Node).answered.emit(true)
	await _frames(2)
	_check(page.step == "top" and int(page.order.id) == order_id and page.work.dough == "ball" and page.work.pieces.is_empty()
		and page.work.actions.is_empty() and page.bowl.full and not page.paused and page._dough.position == Vector2.ZERO,
		"Start over from the pause layer: the same order on a bare board, a new ball in the bowl")
	_check(store.log.size() == sends_before and page.energy_now().value == energy_now and page.topped == -1 and page.bake.is_empty(),
		"Start over sends nothing and takes no Energy")
	_check(page.read_snapshot().get("work", {}).get("dough") == "ball", "the kept pizza is the new ball")
	_ready_dough(page)
	# J2: the app dying mid-pizza (no leaving): back, the same shift and the same order, the pizza kept.
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.5, 0.0))
	page.bench_drag(_at(page, 0.5, 0.0))
	page.bench_release(_at(page, 0.5, 0.0))
	var made: Array = page.work.sauce_grid()
	page._notification(NOTIFICATION_APPLICATION_PAUSED)
	_check(page.paused and _find(page, "PauseLayer") != null, "to the background: paused")
	page.free()
	page = await _open(store)
	resume = _find(page, "ResumeCard")
	_check(resume != null and int(page.order.no) == 3 and int(Shop.shift_of(page.farm).id) == 1 and store.calls == 1,
		"the app died: back, the same shift's #3 with Continue")
	_check(int(page.order.talk_ms) == 3500 and store.farm.pizza.order.has("talk_ms") and int(store.farm.pizza.order.talk_ms) == 3500
		and store.talks.back() == {"type": "pizza_talk", "order_id": 3, "at_ms": 3500, "first_ms": 3500}
		and not FileAccess.file_exists(DIR.path_join(PARCEL + ".talk.json")),
		"SEN-C-504: back, the kept moment goes to the server (not a later one): #3's patience from 3.5 s, as it was")
	resume.continue_pressed.emit()
	await _frames(4)
	_check(page.step == "top" and page.work.sauce_grid() == made, "Continue: the same pizza")
	# K: a lost hand-over is kept and retried; the same pizza is paid once.
	page.pick_tool("topping", "pepperoni")
	await _quick_to_serve(page)
	ms += 20000
	store.lose = "drop"
	await _hand_over(page)
	await _frames(4)
	_check(_find(page, "FailCard") != null and not page.pending.is_empty() and store.served.size() == 1, "a lost hand-over: S08, the pizza kept")
	await _hand_over(page)
	page.hand_over()
	await _frames(4)
	_check(store.served.size() == 1, "on S08 the box is not handed over again (Retry sends it)")
	await page.retry_submit()
	await _frames(4)
	_check(store.served.size() == 2 and page.step == "result", "Retry reads the save, the order still open: the same pizza again, paid")
	# L: the hand-over got through but its answer was lost: Retry shows the result, nothing sent twice.
	await _to_bench(page)
	_check(page.tool.is_empty() and page.work.dough == "flat", "a new order starts with nothing in hand (the dough rolled out here)")
	_check(page._dough.sectors.is_empty() and page._dough.finish == "raw",
		"the next order's dough is raw: none of the last pizza's browning (C-483#54)")
	await _quick_to_serve(page)
	ms += 20000
	store.lose = "after"
	await page.hand_over()
	await _frames(4)
	_check(_find(page, "FailCard") != null and store.served.size() == 3, "the answer lost after the server paid: S08")
	var serves := store.log.count("pizza_serve")
	await page.retry_submit()
	await _frames(4)
	page.show_result_card()
	await _frames(2)
	_check(store.log.count("pizza_serve") == serves and page.step == "result" and _find(page, "ResultCard") != null, "Retry finds it paid in the save: the result, no second hand-over")
	# M: Later leaves with the pizza kept; the next visit hands it over.
	await _to_bench(page)
	await _quick_to_serve(page)
	ms += 20000
	store.lose = "drop"
	await page.hand_over()
	await _frames(4)
	(_find(page, "FailCard") as Node).later_pressed.emit()
	await _frames(3)
	page = await _open(store)
	await _frames(6)
	_check(store.served.size() == 4 and page.step == "result", "Later, then back: the kept pizza is handed over and paid")
	_check(store.farm.pizza.shift == null and Array(store.farm.pizza.last_shift.results).size() == 5 and Shop.order_of(page.farm).is_empty(),
		"that was the fifth: the shift closed, no one waiting")
	# M1: the fifth out of the door: the shift's summary, then Open shop.
	_check(await _until(func(): return page.step == "summary"), "the fifth walks out: the shift's summary")
	var sum := _find(page, "ShiftCard")
	var rows: Array = _find(sum, "Rows").get_children() if sum != null else []
	_check(rows.size() == 5 and str(_find(rows[0], "No").text) == "#1" and str(_find(rows[0], "Result").text) == "Perfect!"
		and str(_find(rows[0], "Coins").text) == "+26" and str(_find(rows[1], "Result").text) == "Let go" and _find(rows[1], "Coins") == null,
		"the summary: each customer #1 to #5, the grade and coins without the tip, Let go for the one let go")
	# SEN-C-483: the shift's tips (by each customer's mood) beside the coins, the coins +104 without them.
	var shift_tips: int = Array(store.farm.pizza.last_shift.results).reduce(func(a, r): return a + int(r.get("tip", 0)), 0)
	var tip_pill := _find(sum, "Tip")
	_check(str(_find(sum, "Total").text) == "+104" and (tip_pill != null) == (shift_tips > 0) and page.tools.is_empty(),
		"the summary: the shift's coins (+104), its tips (%d) beside them, Open shop not yet" % shift_tips)
	_check(not _label_texts(page).any(func(t): return "/5" in t or "/ 5" in t), "no count of the five anywhere")
	(sum as Node).ok_pressed.emit()
	await _frames(2)
	_check(page.step == "counter" and page.tools.keys() == ["open", "book"] and page.tools.open.cost == 40 and _find(page, "ShiftCard") == null,
		"OK: Open shop again, its 40 Energy")
	# M2: Later, an offline visit, then back online: the kept hand-over is still sent (V-1575).
	page.leave()
	await _frames(2)
	page = await _open(store)
	await _to_bench(page)
	await _quick_to_serve(page)
	ms += 20000
	store.lose = "drop"
	await page.hand_over()
	await _frames(4)
	(_find(page, "FailCard") as Node).later_pressed.emit()
	await _frames(3)
	store.lose = "read"
	page = await _open(store)
	_check(page.step == "counter" and FileAccess.file_exists(DIR.path_join(PARCEL + ".json")) and store.served.size() == 4,
		"Later, then an offline visit: the hand-over still kept, nothing sent")
	page.leave()
	await _frames(2)
	page = await _open(store)
	await _frames(6)
	_check(store.served.size() == 5 and page.step == "result" and store.calls == 2 and int(store.farm.pizza.shift.id) == 2
		and int(store.farm.energy.value) == 20, "back online: the kept hand-over is sent and paid (a second shift opened for 40)")
	# N: the second shift's #2 ran out while away (the server let the customer go and closed the shift as expired; its
	# summary leaves them out, C-478#24): Customer left, then the summary with them in it.
	page.queue_free()
	await _frames(2)
	var late: Dictionary = store.farm.pizza.order
	await _write_snapshot({"order_id": int(late.id), "no": 2, "step": "top", "work": {"actions": []}, "topped": -1, "bakes": [], "pending": {}})
	store.farm.pizza.order = null
	store.farm.pizza.last = {"order_id": int(late.id), "no": 2, "result": "expired", "at": ms}
	store._close("expired")
	page = await _open(store)
	var gone := _find(page, "ResumeCard")
	_check(gone != null and str(_find(gone, "Title").text) == "Customer left" and _find(gone, "OK") != null, "an order run out: Customer left, OK")
	(gone as Node).ok_pressed.emit()
	await _frames(3)
	sum = _find(page, "ShiftCard")
	rows = _find(sum, "Rows").get_children() if sum != null else []
	_check(page.step == "summary" and rows.size() == 2 and str(_find(rows[0], "Result").text) == "Perfect!"
		and str(_find(rows[1], "No").text) == "#2" and str(_find(rows[1], "Result").text) == "Left",
		"then the shift's summary: #1 Perfect!, #2 Left (the one whose order ran out)")
	(sum as Node).ok_pressed.emit()
	await _frames(2)
	page.queue_free()
	await _frames(2)
	page = await _open(store)
	_check(page.step == "counter" and _find(page, "ShiftCard") == null, "the summary is shown once")
	# N2: a hand-over kept from before the shift sliced (no cuts in it) is not sent: Continue takes it to be cut.
	page.queue_free()
	await _frames(2)
	var old := ORDER.duplicate(true)
	old.id = 30
	old.at = ms - 60000
	store.farm.pizza.order = old
	store.farm.pizza.seq = 30
	var served_before := store.served.size()
	await _write_snapshot({"order_id": 30, "step": "serve", "work": {"actions": []}, "topped": 1000, "bakes": [[2000, 6200], [6300, 10500]],
		"pending": {"sauce": [], "cheese": [], "toppings": [], "season": [], "bakes": [[2000, 6200], [6300, 10500]], "t": {"topped": 1000, "served": 11000}}})
	page = await _open(store)
	await _frames(4)
	resume = _find(page, "ResumeCard")
	_check(resume != null and store.served.size() == served_before and not store.log.slice(-2).has("pizza_serve"), "an old uncut hand-over is not sent: Continue or Let customer go")
	resume.continue_pressed.emit()
	await _frames(4)
	_check(page.step == "cut" and page.pending.is_empty() and page.bake == {"in_ms": 2000, "out_ms": 10500, "turns": []},
		"Continue: to the cutting board, its two bakes kept as one bake (SEN-C-483)")
	store.farm.pizza.order = null
	clear_snapshot_file()
	# O: short of Energy: the Energy card, nothing sent.
	page.close_modal()
	page._show_counter_empty()
	store.farm.energy.value = 3
	await page.read_farm()
	var sent := store.log.count("pizza_open")
	store.farm.energy.value = 39
	await page.read_farm()
	await page.open_shop()
	await _frames(2)
	_check(_find(page, "EnergyCard") != null and store.log.count("pizza_open") == sent, "39 Energy, short of 40: the Energy card (LOCK-09), the shop not opened")
	# I2: an opening whose answer is lost is read back before opening again.
	page.close_modal()
	store.farm.energy.value = 100
	await page.read_farm()
	store.lose = "after"
	await page.open_shop()
	_check(store.calls == 3 and page.need_sync and page.offline, "the opening's answer lost: the server has opened, the page does not know")
	await page.open_shop()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _hear(page)
	_check(store.calls == 3 and int(page.order.no) == 1 and int(store.farm.energy.value) == 60,
		"the next Open shop reads the save first: the shift's #1 walks in, no second Energy")
	# R: Leave shop with the shift open asks first, saying the Energy is not given back; Cancel; then the shop closed.
	page.open_pause()
	page.ask_leave()
	await _frames(2)
	ask = _find(page, "AskCard")
	_check(ask != null and str(_find(ask, "Question").text) == "Close the shop?"
		and str(_find(ask, "Detail").text) == "Energy won't be refunded."
		and str(_find(ask, "Yes").label) == "Close shop",
		"Leave shop with a shift open: asked first, the Energy not given back")
	ask.answered.emit(false)
	await _frames(2)
	_check(page.paused and _find(page, "PauseLayer") != null and page.is_inside_tree() and not store.log.has("pizza_close"),
		"Cancel: back on the pause layer, nothing sent")
	page.ask_leave()
	await _frames(2)
	var shift_id := int(store.farm.pizza.shift.id)
	var left := [false]
	page.left.connect(func(): left[0] = true)
	(_find(page, "AskCard") as Node).answered.emit(true)
	await _until(func(): return left[0])
	_check(left[0] and store.log.has("pizza_close") and store.farm.pizza.shift == null and str(store.farm.pizza.last_shift.end) == "closed"
		and int(store.farm.pizza.last_shift.id) == shift_id and int(store.farm.energy.value) == 60 and store.farm.pizza.order == null,
		"Close shop: pizza_close, the rest of the shift gone, the Energy not given back, the page gone")
	await _frames(2)
	page = await _open(store)
	_check(page.step == "counter" and page.tools.has("open") and _find(page, "ShiftCard") == null,
		"back: Open shop, no summary for a shop closed by leaving")
	page.open_pause()
	var quits := [false]
	page.left.connect(func(): quits[0] = true)
	page.ask_leave()
	_check(quits[0] and not store.log.slice(-1).has("pizza_close"), "Leave shop with no shift open: no question, just leaves")
	await _frames(2)
	# P: the layout on a phone (1080 × 2400 is 360 × 800) and on a tablet (1600 × 2560 is 400 × 640; less the system
	# bars, which the headless page does not have, about 400 × 600: the result card then leaves no room under the dots):
	# the customer's lines clear of the cards, the heat gauge on screen and clear of the step dots in the oven.
	await _dialogue_cases()
	await _refusal_case()
	await _expired_hand_over_case()
	await _old_server_case()
	await _short_shift_case()
	await _walk_case()
	await _layout_case(Vector2(360, 800), "a phone")
	await _layout_case(Vector2(400, 640), "a tablet")
	await _layout_case(Vector2(400, 600), "a tablet less its bars")
	await _tray_cases()
	await _second_batch_case()
	_sounds()
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PIZZA_SHIFT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## SEN-C-480: a vague order's What? tells the server (pizza_ask; unheard, nothing changes) and then says it plainly; a
## change of mind comes once the sauce is on when a tool other than the sauce is picked, or at Bake in any case (the pizza
## then stays on the bench), once: kept in the ticket and over a leave and Continue.
func _dialogue_cases() -> void:
	_clean()
	next_order = TWISTED
	var store := FakeStore.new(self)
	var page := await _open(store)
	await page.open_shop()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _hear(page)
	var line: String = " ".join(page.talk.lines)
	_check(line == Talk.order_line(page.rules, page.order) and line.contains("sweet little kernels") and not line.contains("corn")
		and not line.contains("mushroom"), "a vague order said in a roundabout way; the change of mind not yet")
	store.lose = "drop"
	await page.ask_again()
	_check(not page._asked() and page.talk.keys.has("what") and " ".join(page.talk.lines) == line and page.talk.is_last(),
		"What? unheard: nothing changes")
	await page.ask_again()
	_check(store.log.count("pizza_ask") == 2 and store.farm.pizza.order.asked and page._asked()
		and page.talk.lines == Talk.repeat_lines(page.rules, page.order) and " ".join(page.talk.lines).contains("corn") and not page.talk.keys.has("what"),
		"What? on a vague order: pizza_ask, then the order plainly")
	await _hear(page)
	await page._take_order()
	await _frames(3)
	_ready_dough(page)
	page.pick_tool("topping", "corn")
	_check(_find(page, "TwistCard") == null and not page.twist_said, "no sauce on yet: no change of mind")
	_check(page._twist_due(true) and not page._twist_due(), "but Bake without the sauce would still hear it first (V-1735)")
	page.pick_tool("sauce", "tomato")
	_brush(page, "")
	_check(_find(page, "TwistCard") == null, "brushing the sauce: not yet")
	page._tool_pressed("bake")
	await _frames(2)
	var twist := _find(page, "TwistCard")
	var changed := Talk.twist_line(page.rules, page.order)
	_check(twist != null and page.step == "top" and page.twist_said and twist.lines == Talk.twist_lines(page.rules, page.order)
		and twist.lines.back() == "Could you add a few mushrooms on one half?" and twist.at == 0 and not twist.keys.okay.is_visible_in_tree(),
		"Bake with the sauce on: the customer changes their mind first (one half, no side), a line at a time, the pizza stays on the bench")
	# SEN-C-673: a finger round it as a phone sends it: the next line, not that and then the last one heard.
	await _device_tap(Vector2(page.size.x * 0.5, page.size.y - 40.0))
	await _frames(1)
	_check(is_instance_valid(twist) and twist.is_last() and twist.keys.okay.is_visible_in_tree() and page._modal != null,
		"a finger round it (touch and its emulated mouse): the next line, with Okay!, the card still up")
	twist.key_pressed.emit("okay")
	await _frames(2)
	_check(_find(page, "TwistCard") == null and page._modal == null, "Okay!: back to the bench")
	page.show_receipt()
	await _frames(2)
	_check(_find(page, "Receipt").said() == [line, Talk.repeat_line(page.rules, page.order), changed], "the ticket keeps all three")
	page.close_modal()
	page.pick_tool("cheese", "mozzarella")
	_check(_find(page, "TwistCard") == null, "said once")
	page.leave()
	await _frames(3)
	page = await _open(store)
	var resume := _find(page, "ResumeCard")
	_check(resume != null and str(_find(resume, "Title").text) == Talk.name_of(page.order) and _find(resume, "Preview") == null,
		"back: Continue with the customer's name, no picture of the order")
	resume.continue_pressed.emit()
	await _frames(4)
	page.pick_tool("topping", "corn")
	page._tool_pressed("bake")
	await _frames(2)
	_check(page.twist_said and _find(page, "TwistCard") == null and page.step == "bake", "continued: said already, Bake goes to the oven")
	page.queue_free()
	await _frames(2)
	next_order = ORDER
	_clean()

## C-483#104: a pizza the server refuses (PIZZA_INPUT): its notice, OK, and the order back at the counter with no box
## left standing there.
func _refusal_case() -> void:
	_clean()
	var store := FakeStore.new(self)
	var page := await _open(store)
	await _to_bench(page)
	await _quick_to_serve(page)
	ms += 20000
	store.refuse = true
	await _hand_over(page)
	await _frames(4)
	var notice := _find(page, "NoticeCard")
	_check(notice != null and store.log.has("pizza_serve") and store.served.is_empty(), "a refused pizza: the notice, nothing paid")
	if notice != null: (notice as Node).ok_pressed.emit()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _hear(page)
	await _frames(2)
	_check(page.step == "order" and int(page.order.id) == 1 and (page._box == null or not is_instance_valid(page._box))
		and page._station.find_children("Box", "", true, false).filter(func(n): return not n.is_queued_for_deletion()).is_empty(),
		"OK: the same order back at the counter, the refused box gone from it")
	page.queue_free()
	await _frames(2)
	_clean()

## C-506: the order ran out just as its pizza was handed over (the server let the customer go and closed the shift):
## "The customer has left." once; OK goes on to the summary, no Customer left card after it. Coming back in after such an
## expiry still shows Customer left first (`_expired_last_case`).
func _expired_hand_over_case() -> void:
	_clean()
	var store := FakeStore.new(self)
	var page := await _open(store)
	await _to_bench(page)
	await _quick_to_serve(page)
	ms += 20000
	store.expire = true
	await _hand_over(page)
	await _frames(4)
	var notice := _find(page, "NoticeCard")
	_check(notice != null and _label_texts(notice).has("The customer has left.") and store.served.is_empty()
		and Shop.shift_summary(store.farm).get("end") == "expired", "handed over after the order ran out: The customer has left., nothing paid")
	if notice != null: (notice as Node).ok_pressed.emit()
	await _frames(4)
	var sum := _find(page, "ShiftCard")
	var rows: Array = _find(sum, "Rows").get_children() if sum != null else []
	_check(_find(page, "ResumeCard") == null and page.step == "summary" and rows.size() == 1 and str(_find(rows[0], "Result").text) == "Left",
		"OK: straight on to the summary (#1 Left), no second Customer left")
	page.queue_free()
	await _frames(2)
	_clean()

## SEN-C-504: a server from before pizza_talk (SCHEMA for a batch with it): the moment is forgotten, the hand-over goes
## again without it and is paid; the patience as that server counts it.
func _old_server_case() -> void:
	_clean()
	var store := FakeStore.new(self)
	store.old_server = true
	var page := await _open(store)
	await _to_bench(page)
	_check(store.log.has("pizza_talk") and not page.order.has("talk_ms") and not FileAccess.file_exists(DIR.path_join(PARCEL + ".talk.json")),
		"SEN-C-504, a server without pizza_talk: the moment refused and forgotten, the page counts as that server does")
	await _quick_to_serve(page)
	ms += 20000
	await _hand_over(page)
	await _frames(4)
	_check(store.served.size() == 1 and page.step == "result" and store.log.slice(-1) == ["pizza_serve"],
		"SEN-C-504, a server without pizza_talk: the hand-over goes without it and is paid")
	page.queue_free()
	await _frames(2)
	_clean()

## SEN-C-774 (LOCK-16 复议 SEN-Q-1231, R45): the page opened from the greeting's Short shift key: the counter's Open shop
## at the short shift's 24 Energy; short of it the same Energy card (LOCK-09) and nothing sent; with it one pizza_open with
## `short`, 24 taken, three customers and the summary after the third. From Work (no `short`) it stays 40 for five.
func _short_shift_case() -> void:
	_clean()
	var store := FakeStore.new(self)
	var page := await _open(store, true)
	_check(page.short_open() and page.tools.open.cost == 24 and page.tools.open.text == "Open shop" and page.energy_chip.next_cost == 24,
		"SEN-C-774: from Short shift, Open shop and the Energy capsule show the short shift's 24")
	store.farm.energy.value = 23
	await page.read_farm()
	await page.open_shop()
	await _frames(2)
	var card := _find(page, "EnergyCard")
	_check(card != null and store.opens.is_empty() and store.log.count("pizza_open") == 0,
		"SEN-C-774: 23 Energy, short of 24: the same Energy card (LOCK-09), nothing sent")
	page.close_modal()
	store.farm.energy.value = 30
	await page.read_farm()
	await page.open_shop()
	_check(store.opens == [{"type": "pizza_open", "short": true}] and page.energy_now().value == 6
		and int(Shop.shift_of(page.farm).size) == 3 and Shop.shift_of(page.farm).get("short", false) == true and int(page.order.no) == 1,
		"SEN-C-774: 30 Energy: one pizza_open with short, 24 taken (6 left), a shift of 3, its #1")
	await _until(func(): return page.step == "order" and page.talk != null)
	page.queue_free()
	await _frames(2)
	# The three customers let go on the server: the summary of 3 on the next visit.
	var p: Dictionary = store.farm.pizza
	for k in 2: p.shift.results.append({"no": k + 1, "order_id": 200 + k, "result": "dropped"})
	p.order.no = 3
	store._after("dropped", 0)
	_check(p.shift == null and int(p.last_shift.size) == 3 and Array(p.last_shift.results).size() == 3, "SEN-C-774: the third closes the short shift")
	# From Work (no short) the same page stays 40 for five.
	_clean()
	store = FakeStore.new(self)
	page = await _open(store)
	_check(not page.short_open() and page.tools.open.cost == 40, "SEN-C-774: from Work, Open shop stays 40")
	await page.open_shop()
	_check(store.opens == [{"type": "pizza_open"}] and page.energy_now().value == 60 and int(Shop.shift_of(page.farm).size) == 5,
		"SEN-C-774: from Work, one plain pizza_open: 40 taken, five customers")
	page.queue_free()
	await _frames(2)
	_clean()

## SEN-C-647: the rules' talk_max_ms (12 s) counts from the customer's first line at the counter, not from when the server
## has them reach it (the walk in, C-637#29's 10 s): a long walk leaves the whole 12 s to read; past them the patience runs
## all the same; the first line's moment goes with pizza_talk, at most the rules' walk_max_ms.
func _walk_case() -> void:
	_clean()
	var store := FakeStore.new(self)
	var page := await _open(store)
	var rules: Dictionary = Shop.rules()
	_check(int(rules.patience.talk_max_ms) == 12000 and int(rules.patience.walk_max_ms) == 20000, "SEN-C-647: 12 s to read, a first line by 20 s")
	# #1 walks in for 10.3 s, then reads 3 s: their patience from 13.3 s (before: 12 s, 1.7 s to read).
	await page.open_shop()
	ms += 10300
	await _until(func(): return page.step == "order" and page.talk != null)
	await _frames(1)
	ms += 3000
	await _frames(1)
	_check(page.ticket.patience == 1.0 and not store.log.has("pizza_talk"), "SEN-C-647: 13.3 s after reaching the counter, 3 s into talking: patience full")
	await _hear(page)
	await _frames(2)
	_check(store.talks.back() == {"type": "pizza_talk", "order_id": 1, "at_ms": 13300, "first_ms": 10300}
		and int(store.farm.pizza.order.talk_ms) == 13300 and int(page.order.talk_ms) == 13300 and page.ticket.patience == 1.0,
		"SEN-C-647: a 10.3 s walk in, 3 s of reading: the server has 13.3 s, the first line's moment with it")
	# #2 walks in for 10.3 s and is not read on: full until 12 s after their first line, then the patience runs.
	await page._let_go()
	ms += 1500 + 10300
	await _until(func(): return page.step == "order" and int(page.order.get("no", 0)) == 2 and page.talk != null)
	await _frames(1)
	ms += 12000
	await _frames(2)
	_check(page.ticket.patience == 1.0, "SEN-C-647: 12 s after the first line, still talking: patience full")
	ms += 1000
	await _frames(2)
	_check(page.ticket.patience < 1.0 and page.ticket.patience > 0.99, "a second more: their patience runs, as the server starts it anyway")
	await _hear(page)
	await _frames(2)
	_check(store.talks.back() == {"type": "pizza_talk", "order_id": 2, "at_ms": 22300, "first_ms": 10300}
		and int(store.farm.pizza.order.talk_ms) == 22300 and int(page.order.talk_ms) == 22300,
		"SEN-C-647: said at 23.3 s: the moment at most 12 s after the first line (22.3 s)")
	# #3 held up for 30 s (a pause): the first line counts at most 20 s after reaching the counter.
	await page._let_go()
	ms += 1500 + 30000
	await _until(func(): return page.step == "order" and int(page.order.get("no", 0)) == 3 and page.talk != null)
	await _hear(page)
	await _frames(2)
	_check(store.talks.back() == {"type": "pizza_talk", "order_id": 3, "at_ms": 30000, "first_ms": 20000}
		and int(store.farm.pizza.order.talk_ms) == 30000,
		"SEN-C-647: a first line 30 s after reaching the counter goes as 20 s (walk_max_ms); 30 s within its 12 s")
	page.queue_free()
	await _frames(2)
	_clean()

## One shift on a page of this size: the order, the brick oven, the cuts and the box, the hand-over and the result, its layout
## checked at each.
func _layout_case(view: Vector2, label: String) -> void:
	_clean()
	var store := FakeStore.new(self)
	var page := await _open(store)
	page.set_anchors_preset(Control.PRESET_TOP_LEFT)
	page.size = view
	await _frames(2)
	var phone := view.y / view.x > 2.0
	var head: Vector2 = page._station_point(page.HEAD)
	var under_chin: float = page._station_point(page.CHIN).y + page.Cards.TalkCard.TAIL
	# The result stays up while its layout is checked (the shift's flow would take it away).
	page.result_hold_s = 60.0
	await page.open_shop()
	await _until(func(): return page.step == "order" and page.talk != null)
	await _frames(3)
	var on_screen := true
	for guard in 20:
		var said: Rect2 = page.talk.get_global_rect()
		on_screen = on_screen and said.position.y > head.y + 40.0 and is_equal_approx(said.position.y, under_chin) \
			and said.position.y < view.y * 0.5 and said.end.y <= view.y - 16.0 + 0.5 and said.position.x >= 12.0 \
			and said.end.x <= view.x - 12.0 + 0.5 and page.talk.line_count() <= 2
		if page.talk.is_last(): break
		page.talk.tap()
		await _frames(1)
	_check(page.step == "order" and on_screen, label + ": each of the customer's lines right under their face, in the upper half, on the screen, two lines at most")
	await page._take_order()
	await _frames(3)
	# SEN-C-481: the dough bowl and Bake at the bench's foot (SEN-C-694: no bin or Undo): on screen, apart, off the board.
	var foot: Array = [page.bowl.get_rect(), page.tools.bake.get_global_rect()]
	var screen := Rect2(Vector2.ZERO, view)
	var apart := true
	for i in foot.size():
		for j in range(i + 1, foot.size()): if (foot[i] as Rect2).intersects(foot[j]): apart = false
	var board_foot: float = page._station_point(Vector2(0, 6 + 148)).y
	_check(apart and foot.all(func(r): return screen.encloses(r)) and page.bowl.get_rect().position.y >= board_foot - 8.0
		and _find(page, "Bin") == null and _find(page, "Undo") == null, label + ": the dough bowl at the foot, clear of Bake and the board; no bin, no Undo")
	_ready_dough(page)
	page.pick_tool("sauce", "tomato")
	page.bench_press(_at(page, -0.5, 0.0))
	page.bench_drag(_at(page, 0.5, 0.0))
	page.bench_release(_at(page, 0.5, 0.0))
	page._tool_pressed("bake")
	await _frames(2)
	page.push_in()
	await _wait(0.5)
	ms += 4000
	await _frames(3)
	# The view closed in on the oven floor: the gauge on the screen, under the pizza, clear of the step dots.
	var gauge: Rect2 = page.heat.get_rect()
	var centre: Vector2 = page._dough.get_global_transform_with_canvas().origin
	_check(gauge.end.y <= view.y and gauge.position.y > centre.y and not gauge.intersects(page.steps_view.get_rect())
		and centre.y > page.steps_view.position.y, label + ": in the oven the gauge on screen under the pizza, clear of the step dots")
	# C-499 (K13): the circle to turn the pizza and the arrow down the peel whole on the screen.
	var inside := screen.grow(-page.HINT_EDGE + 0.5)
	var turn_hint: Rect2 = page.hint.get_rect()
	_check(page.hint.visible and page.hint.kind == "turn" and inside.encloses(turn_hint)
		and absf(turn_hint.get_center().x - centre.x) < 1.0, label + ": the circle round the pizza whole on the screen")
	page._show_hint("down")
	var down_hint: Rect2 = page.hint.get_rect()
	_check(inside.encloses(down_hint) and down_hint.get_center().x > centre.x, label + ": the arrow down the peel whole on the screen, right of the middle")
	print("%s: oven hints turn %s, down %s" % [label, turn_hint, down_hint])
	ms += 5000
	await _frames(2)
	page.pull_out()
	await _wait(0.8)
	await _frames(2)
	await _cut_and_box(page, [90, 30, 150], label)
	ms += 20000
	_check(page.step == "serve" and page._customer_rect().has_area() and not page._customer_rect().has_point(_counter_box(page)),
		label + ": the box on the counter clear of where it is handed over")
	await _hand_over(page)
	await _frames(4)
	var verdict_at: Rect2 = page.talk.get_global_rect()
	_check(page.step == "result" and is_equal_approx(verdict_at.position.y, under_chin) and verdict_at.end.y <= view.y - 16.0 + 0.5,
		label + ": the verdict right under the customer's face")
	page.show_result_card()
	await _frames(3)
	var sheet_top: float = float(page._modal.get_meta("sheet_top", INF)) if page._modal != null else INF
	var line: Rect2 = page.talk.get_global_rect()
	_check(not page.talk.visible or (line.end.y <= sheet_top - 4.0 and line.position.y >= page.steps_view.position.y + 24.0),
		label + ": the verdict over the result card, under the step dots, or out of its way")
	page.close_modal()
	await _frames(2)
	_check(page.talk.visible and is_equal_approx(page.talk.get_global_rect().position.y, under_chin), label + ": the card gone, the words back under the face")
	print("%s: view %s, sheet top %.0f, words %.0f–%.0f (%s), dots %.0f, gauge %.0f (pizza %.0f)" % [label, view, sheet_top, line.position.y,
		line.end.y, "shown" if page.talk.visible else "hidden", page.steps_view.position.y, gauge.position.y, centre.y])
	page.queue_free()
	await _frames(2)
	_clean()

## Q: SEN-C-449 a veteran's 13 trays, on a phone (360 × 800), a short wide screen (360 × 576) and a 1600 × 2560
## tablet under the project's expand stretch (400 × 640). R: an order whose trays fit keeps C-439's row. S (C-499): a
## shift whose last customer ran out while away, nothing of theirs kept here.
func _tray_cases() -> void:
	for view: Vector2 in [Vector2(360, 800), Vector2(360, 576), Vector2(400, 640)]:
		await _most_trays(view)
	next_order = ORDER
	var store := FakeStore.new(self)
	var page := await _open(store)
	page.set_anchors_preset(Control.PRESET_TOP_LEFT)
	page.size = Vector2(360, 800)
	await _frames(2)
	await _to_bench(page)
	var row: Array = page._trays.get_children()
	var span := Rect2(row[0].get_global_rect().position, Vector2.ZERO)
	for tray: Control in row: span = span.merge(tray.get_global_rect())
	_check(row.size() == 5 and row.all(func(t): return t.well == TRAY_WELL and t.size == Vector2(TRAY_WELL, 102))
		and absf(span.get_center().x - 180.0) < 0.6
		and is_equal_approx(row[1].get_global_rect().position.x - row[0].get_global_rect().end.x, 2.0)
		and row[0].get_global_rect().position.distance_to(Vector2(36, 228 - 102 * 0.62)) < 0.5,
		"five trays fit: one row centred with the gap 2 over the well rail as before (C-439: the first at 36, 164.76)")
	page.queue_free()
	await _frames(2)
	_clean()
	await _expired_last_case()

## SEN-C-781: a level-20 shift: the trays before the oven in two tabs; the first pick of a new ingredient shows its gesture;
## a bacon strip and the cheese crust drawn (one stroke a piece); after the oven its own step with only its trays, basil
## a tap a leaf and parmesan scattered by a drag, the baked toppings staying put; Slice from there; the hand-over sends
## what went on after the oven and the strokes apart.
func _second_batch_case() -> void:
	next_order = {"look_seed": 31, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": false, "kind": "plain",
		"halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"bacon": "normal"}, "season": [], "after": {"basil": "normal"}},
			"R": {"sauce": "tomato", "cheese": true, "toppings": {"bacon": "normal"}, "season": [], "after": {"basil": "normal"}}},
		"slices": 6, "special": "corn", "difficulty": 4, "name": "Bacon & Basil"}
	var store := FakeStore.new(self)
	store.farm.pizza.level = 20
	store.farm.pizza.xp = 2845
	var page := await _open(store)
	page.set_anchors_preset(Control.PRESET_TOP_LEFT)
	page.size = Vector2(360, 800)
	await _frames(2)
	await _to_bench(page)
	_check(page.step_list() == ["order", "top", "bake", "dress", "cut", "box", "serve"], "from level 11 a step after the oven, before the cutter")
	var shown: Array = page._trays.get_children().map(func(t): return t.id)
	_check(is_instance_valid(page._tabs) and shown == ["tomato", "cream", "pesto", "mozzarella", "cheese_crust", "chili", "herbs"],
		"17 trays before the oven: two tabs, the base, the crust and the sprinkles first")
	page._tabs.get_child(1).pressed.emit()
	await _frames(2)
	shown = page._trays.get_children().map(func(t): return t.id)
	_check(shown.size() == 10 and shown.has("bacon") and shown.has("shrimp") and page._tabs.at == 1, "the toppings' tab: the ten toppings")
	page.pick_tool("topping", "bacon")
	await _frames(1)
	_check(is_instance_valid(page.demo) and page.demo.kind == "line", "bacon taken up the first time: its gesture shown, a line drawn")
	for y in [0.35, -0.35]:
		for x0 in [-0.85, 0.15]:
			page.bench_press(_at(page, x0, y))
			for k in 8: page.bench_drag(_at(page, x0 + 0.09 * (k + 1), y))
			page.bench_release(_at(page, x0 + 0.72, y))
	_check(page.work.strokes().size() == 4 and page.work.points("top").is_empty(), "four bacon strips drawn, two a half: strokes, not pieces")
	_tap(page, 0.3, 0.6)
	_check(page.work.strokes().size() == 4, "a tap with bacon in hand draws nothing")
	page._tabs.get_child(0).pressed.emit()
	await _frames(2)
	page.pick_tool("crust", "cheese_crust")
	var ring: Array = []
	for k in 36: ring.append(Vector2.from_angle(deg_to_rad(k * 10.0)) * 0.96)
	page.bench_press(_at(page, ring[0].x, ring[0].y))
	for q: Vector2 in ring: page.bench_drag(_at(page, q.x, q.y))
	page.bench_release(_at(page, ring[-1].x, ring[-1].y))
	_check(page.work.strokes().size() == 5 and page.work.strokes()[4].id == "cheese_crust", "the crust drawn round the rim, one stroke")
	page.pick_tool("sauce", "tomato")
	_brush(page, "")
	page._tool_pressed("bake")
	await _frames(2)
	page.push_in()
	await _frames(2)
	ms += 9000
	await _frames(2)
	page.pull_out()
	await _wait(0.8)
	await _frames(2)
	shown = page._trays.get_children().map(func(t): return t.id)
	_check(page.step == "dress" and page._station_name == "cut" and shown == ["basil", "parmesan", "arugula", "burrata", "balsamic", "truffle"]
		and not is_instance_valid(page._tabs) and page.tools.has("slice"), "out of the oven: the step after it, only its trays, Slice on")
	page.pick_tool("after", "basil")
	for k in 6:
		var a := deg_to_rad(120.0 + 60.0 * k)
		_tap(page, cos(a) * 0.6, sin(a) * 0.6)
	page.pick_tool("after", "parmesan")
	page.bench_press(_at(page, -0.6, 0.1))
	for k in 24: page.bench_drag(_at(page, -0.6 + 0.05 * (k + 1), 0.1))
	page.bench_release(_at(page, 0.6, 0.1))
	var after: Array = page.work.points("after", false)
	var shavings := after.filter(func(p): return p[0] == "parmesan").size()
	_check(after.filter(func(p): return p[0] == "basil").size() == 6 and shavings >= 6 and shavings <= 9,
		"basil a tap a leaf; parmesan a drag scattering a few shavings (%d)" % shavings)
	page.tool = {}
	var strips: Array = page.work.strokes()
	var strip: Dictionary = page.work.pieces.filter(func(p): return p.id == "bacon")[0]
	page.bench_press(_at(page, float(strip.x), float(strip.y)))
	page.bench_drag(_at(page, 0.0, -0.8))
	page.bench_release(_at(page, 0.0, -0.8))
	_check(page.work.strokes() == strips, "after the oven the baked bacon is not moved")
	await _cut_and_box(page, [90, 30, 150])
	ms += 20000
	await _hand_over(page)
	await _until(func(): return not store.served.is_empty())
	var sent: Dictionary = store.served.back() if not store.served.is_empty() else {}
	_check(Array(sent.get("lines", [])).map(func(l): return l.id) == ["bacon", "bacon", "bacon", "bacon", "cheese_crust"]
		and Array(sent.get("after", [])).size() == 6 + shavings and Array(sent.get("toppings", [])).is_empty(),
		"the hand-over sends the strokes and what went on after the oven apart from the toppings")
	# The recipe book and a level-up card at level 20 fit a 360 wide screen (the cards 336 wide): the ingredients' longer
	# placements wrap in their rows (SEN-C-781 review).
	var everything := store.farm.duplicate(true)
	var book: Control = page.Cards.RecipeBook.new(336.0, page.rules, Shop.raw_rules(), everything, true)
	var up: Control = page.Cards.ShiftCard.new(336.0, {"id": 9, "end": "done", "size": 6, "coins": 0, "tip": 0, "results": [],
		"xp": 0, "level_from": 10, "level": 20, "learned": []}, page.rules, Shop.raw_rules(), everything)
	for card: Control in [book, up]: root.add_child(card)
	await _frames(3)
	_check(book.get_combined_minimum_size().x <= 336.5 and up.get_combined_minimum_size().x <= 336.5,
		"the level-20 recipe book and a level-up card from 10 to 20 stay 336 wide (%s, %s)" % [book.get_combined_minimum_size().x,
			up.get_combined_minimum_size().x])
	for card: Control in [book, up]: card.queue_free()
	page.queue_free()
	await _frames(2)
	_clean()

## S (C-499, S9⑤): the last of a shift ran out while away before anything was made for them (no pizza kept here): the
## page comes back to Customer left, then the summary with them in it, as when a pizza was kept.
func _expired_last_case() -> void:
	var store := FakeStore.new(self)
	var page := await _open(store)
	await page.open_shop()
	await _until(func(): return page.step == "order" and page.talk != null)
	page.queue_free()
	await _frames(2)
	var p: Dictionary = store.farm.pizza
	var late: Dictionary = p.order
	for k in 4: p.shift.results.append({"no": k + 1, "order_id": 100 + k, "result": "dropped"})
	late.no = 5
	p.order = null
	p.last = {"order_id": int(late.id), "no": 5, "result": "expired", "at": ms}
	store._close("expired")
	_check(not FileAccess.file_exists(DIR.path_join(PARCEL + ".json")), "S: nothing kept here for the last customer")
	page = await _open(store)
	var gone := _find(page, "ResumeCard")
	_check(gone != null and str(_find(gone, "Title").text) == "Customer left" and _find(page, "ShiftCard") == null,
		"S: the last customer ran out: Customer left first, not the summary")
	if gone != null: (gone as Node).ok_pressed.emit()
	await _frames(3)
	var sum := _find(page, "ShiftCard")
	var rows: Array = _find(sum, "Rows").get_children() if sum != null else []
	_check(page.step == "summary" and rows.size() == 5 and str(_find(rows[4], "No").text) == "#5" and str(_find(rows[4], "Result").text) == "Left",
		"S: OK, then the summary: #5 Left")
	page.queue_free()
	await _frames(2)
	_clean()

## Every Label's text under a node.
func _label_texts(n: Node) -> Array:
	return n.find_children("*", "Label", true, false).map(func(l): return str(l.text))

func clear_snapshot_file() -> void:
	if FileAccess.file_exists(DIR.path_join(PARCEL + ".json")): DirAccess.remove_absolute(DIR.path_join(PARCEL + ".json"))

func _write_snapshot(snap: Dictionary) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(DIR.path_join(PARCEL + ".json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(snap))
	f.close()

## SEN-C-449 on a `view` sized page: a veteran's bench (13 trays, 11 of them the order's) has every one, all whole on the
## screen at once in two rows (C-499: nothing to slide to), over the pizza; a press going down from the herbs, last of all,
## puts a pinch on the pizza, and a sideways one from a tray takes from it as any drag does.
func _most_trays(view: Vector2) -> void:
	next_order = MOST_TRAYS
	var store := FakeStore.new(self)
	store.farm.pizza.served = 50
	store.farm.pizza.level = 10
	var page := await _open(store)
	page.set_anchors_preset(Control.PRESET_TOP_LEFT)
	page.size = view
	await _frames(2)
	await _to_bench(page)
	var where := "%dx%d" % [int(view.x), int(view.y)]
	var row: Array = page._trays.get_children()
	var asked: Array = page._tray_list.filter(func(t): return Shop.asks(page.order, t.kind, t.id))
	_check(page.step == "top" and row.size() == 13 and asked.size() == 11, "%s: a veteran's 13 trays on the bench, the order's 11 among them" % where)
	var screen := Rect2(Vector2.ZERO, view).grow(-page.TRAY_EDGE * 0.5)
	var wells: Array = row.map(func(t): return Rect2(t.get_global_rect().end - Vector2(t.well, t.well), Vector2(t.well, t.well)))
	var tops: Array = []
	for t: Control in row: if not tops.has(t.get_global_rect().position.y): tops.append(t.get_global_rect().position.y)
	var apart := true
	for i in wells.size():
		for j in range(i + 1, wells.size()): if (wells[i] as Rect2).intersects(wells[j]): apart = false
	var span := Rect2(row[0].get_global_rect().position, Vector2.ZERO)
	for t: Control in row: span = span.merge(t.get_global_rect())
	_check(row.all(func(t): return screen.encloses(t.get_global_rect())) and tops.size() == 2 and apart
		and row.all(func(t): return t.well >= 40.0 and t.well == row[0].well), "%s: every tray whole on the screen, in two rows of the same wells (%.0f), none over another" % [where, row[0].well])
	_check(absf(span.get_center().x - view.x * 0.5) < 1.0 and span.end.y <= _at(page, 0.0, -1.0).y + 40.0
		and span.position.y >= page.steps_view.position.y + 24.0 - 0.5, "%s: the rows centred under the step dots, over the pizza" % where)
	var last: Control = row[row.size() - 1]
	# C-506: an ingredient of the lower row lifted out of its well (at the lift's overshoot too) stays under the upper row.
	var upper_bottom: float = row.filter(func(t): return is_equal_approx(t.get_global_rect().position.y, tops.min())) \
		.map(func(t): return t.get_global_rect().end.y).max()
	last.picked.emit()
	await _wait(0.3)
	var lifted: Rect2 = last.held_rect(last.lift)
	var peak: float = last.get_global_rect().position.y + last.held_top()
	_check(last.picked_now and last.lift > 0.99 and lifted.position.y < last.size.y - last.well and peak >= upper_bottom
		and peak >= last.get_global_rect().position.y,
		"%s: the lower row's ingredient lifted out of its well, its top (%.1f) under the upper row (%.1f)" % [where, peak, upper_bottom])
	last.picked.emit()
	await _frames(2)
	await _finger(last, last.get_global_rect().get_center(), _at(page, -0.5, 0.2))
	_check(page.work.pieces.any(func(p): return p.k == "season" and p.id == "herbs"), "%s: the herbs dragged down onto the pizza" % where)
	var from: Vector2 = row[3].get_global_rect().get_center()
	await _finger(row[3], from, from + Vector2(-60, 6))
	_check(page._trays.get_children() == row and row.all(func(t): return screen.encloses(t.get_global_rect())),
		"%s: a sideways press moves no tray" % where)
	page.queue_free()
	await _frames(2)
	_clean()

## A finger on `tray` from `from` to `to` (screen points), in a few moves, as the device sends it: the touch and the
## mouse it emulates, each in the tray's own coordinates at that moment.
func _finger(tray: Control, from: Vector2, to: Vector2) -> void:
	var local := func(at: Vector2) -> Vector2: return tray.get_global_transform_with_canvas().affine_inverse() * at
	var down := InputEventScreenTouch.new()
	down.pressed = true
	down.position = local.call(from)
	tray._gui_input(down)
	for k in range(1, 9):
		var at := from.lerp(to, k / 8.0)
		var drag := InputEventScreenDrag.new()
		drag.position = local.call(at)
		tray._gui_input(drag)
		var move := InputEventMouseMotion.new()
		move.position = local.call(at)
		tray._gui_input(move)
		await _frames(1)
	var up := InputEventScreenTouch.new()
	up.pressed = false
	up.position = local.call(to)
	tray._gui_input(up)
	await _frames(2)

## SEN-C-673: a phone sends one finger twice, as the touch and as the left mouse button Godot emulates from it
## (emulate_mouse_from_touch, on by default; device DEVICE_ID_EMULATION), the mouse first. Each tap on the words, a
## mouse click or a touch alone, is one line; so is a finger's pair. A bench object's press is one press.
func _one_tap_each(page: Control) -> void:
	var card: Control = page.Cards.TalkCard.new("Ivy", ["One.", "Two.", "Three.", "Four.", "Five."], 336.0, [{"id": "okay", "text": "Okay!"}])
	page._hud.add_child(card)
	var tapped := [0]
	card.tapped.connect(func(): tapped[0] += 1)
	var mid: Vector2 = card.size * 0.5
	for pressed in [true, false]:
		card._gui_input(_pointer(InputEventMouseButton.new(), pressed, mid, true))
		card._gui_input(_pointer(InputEventScreenTouch.new(), pressed, mid, false))
	_check(card.at == 1 and card.line == "Two.", "SEN-C-673: a finger (its emulated mouse and the touch) on the words: one line")
	for pressed in [true, false]: card._gui_input(_pointer(InputEventMouseButton.new(), pressed, mid, false))
	_check(card.at == 2 and card.line == "Three.", "a mouse click on the words: one line")
	for pressed in [true, false]: card._gui_input(_pointer(InputEventScreenTouch.new(), pressed, mid, false))
	_check(card.at == 3 and card.line == "Four.", "a touch alone on the words: one line")
	for pressed in [true, false]:
		card._gui_input(_pointer(InputEventMouseButton.new(), pressed, mid, true))
		card._gui_input(_pointer(InputEventScreenTouch.new(), pressed, mid, false))
	_check(card.is_last() and card.line == "Five." and tapped[0] == 0 and card.keys.okay.visible,
		"the last line by a finger: its keys, and not heard at once (no tap left over)")
	card.free()
	var key: Control = page.Parts.Tool.new(null, "Bake")
	page._hud.add_child(key)
	key.size = key.custom_minimum_size
	var presses := [0]
	key.pressed.connect(func(): presses[0] += 1)
	for pressed in [true, false]:
		key._gui_input(_pointer(InputEventMouseButton.new(), pressed, key.size * 0.5, true))
		key._gui_input(_pointer(InputEventScreenTouch.new(), pressed, key.size * 0.5, false))
	_check(presses[0] == 1, "SEN-C-673: a finger on a bench object (Bake): one press, not Bake and then Push in (%d)" % presses[0])
	key.free()

## A left button or touch press / release at `at`; `emulated`: as Godot emulates it from the other (DEVICE_ID_EMULATION).
static func _pointer(e: InputEvent, pressed: bool, at: Vector2, emulated: bool) -> InputEvent:
	if e is InputEventMouseButton:
		e.button_index = MOUSE_BUTTON_LEFT
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		e.global_position = at
	e.pressed = pressed
	e.position = at
	if emulated: e.device = InputEvent.DEVICE_ID_EMULATION
	return e

## A tap at `at` (the root viewport's points) as a phone sends it, through the viewport's GUI (root.push_input in local
## coordinates, past the window's stretch; the headless display server does not hand Input.parse_input_event events on):
## the emulated left mouse button first, then the touch.
func _device_tap(at: Vector2) -> void:
	for pressed in [true, false]:
		root.push_input(_pointer(InputEventMouseButton.new(), pressed, at, true), true)
		var t := InputEventScreenTouch.new()
		t.index = 0
		root.push_input(_pointer(t, pressed, at, false), true)
		await process_frame

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

## C-692 (SEN-C-690 §2.6): over the whole run, the pizzeria's moments each made their sound (Sfx.counts).
## Not reached here: a fire that shifts side (Z11), a burnt pizza (Z13), a Great or Okay grade (K16, K15).
func _sounds() -> void:
	var c: Dictionary = Sfx.counts
	var missing: Array = []
	for name in ["sfx_pizza_bell", "sfx_pizza_dough", "sfx_pizza_cheese", "sfx_pizza_topping", "sfx_pizza_trash", "sfx_pizza_oven_in",
			"sfx_pizza_flare", "sfx_pizza_oven_out", "sfx_pizza_slice", "sfx_pizza_box", "sfx_pizza_serve", "sfx_cook_fanfare",
			"sfx_coin", "sfx_pizza_leave", "sfx_pizza_close"]:
		if int(c.get(name, 0)) == 0: missing.append(name)
	_check(missing.is_empty(), "C-692: every pizzeria moment the run reaches made its sound (none: %s; heard %s)" % [missing, c])
	_check(int(c.get("sfx_pizza_oven_out", 0)) <= int(c.get("sfx_pizza_oven_in", 0)) and int(c.get("sfx_pizza_box", 0)) <= int(c.get("sfx_pizza_slice", 0)),
		"C-692: out of the oven only after in, a box shut only after slicing (%d in, %d out)" % [int(c.get("sfx_pizza_oven_in", 0)), int(c.get("sfx_pizza_oven_out", 0))])
