extends SceneTree
## C-439 / C-440: the pizza shift's client logic (modules/dynamic_farm/pizza_shop.gd, pizza_work.gd), headless. The
## rules as the client reads them (SEN-Q-697's numbers from dynamic_farm.json, slicing and boxing on), the 36 cells as
## SEN-C-437 defines them, the paint and pieces adding up to the grids and points the server takes (undo and a snapshot
## round trip give the same), the order worded for the card, the trays, SEN-C-481's piece counts (every piece once, by
## its half; T-01), the dough's states and the strokes' ways (GEN-003, GEN-004), the guide lines and a
## swipe read as a cut the way the server counts cuts, the submission's shape and timings, and reading a settled order
## back from the save. SEN-C-478: the shop opened for 40 Energy a shift of 5, an order asking for no bakes (one is right),
## a seasoning's pinches counted as the toppings' pieces, the shift's next customer waiting in the save. SEN-C-479: the
## shift's summary read from the save (a customer whose order ran out added from `pizza.last`, C-478#24).
const Shop = preload("res://modules/dynamic_farm/pizza_shop.gd")
const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
var checks := 0
var failures := 0

## An order from before SEN-C-478 (it says its bakes): left cheese and pepperoni, right sauce only.
const HALF_HALF := {"id": 3, "at": 1000, "look_seed": 7, "personality": "easygoing", "critic": false, "vague": false, "asked": false,
	"split": true, "halves": {"L": {"sauce": "tomato", "cheese": true, "toppings": {"pepperoni": "normal"}, "season": []},
		"R": {"sauce": "tomato", "cheese": false, "toppings": {}, "season": []}}, "bake": 2, "slices": 6, "special": "corn", "difficulty": 4}
## SEN-C-449: the most trays an order can ask for under the rules (veteran band, difficulty 11: target 9 + 1 after five
## perfect, + 1): cream, three toppings and both seasonings on one half, three other toppings on the other.
const MOST_TRAYS := {"id": 9, "at": 1000, "look_seed": 7, "personality": "regular", "critic": false, "vague": false, "asked": false,
	"split": true, "halves": {"L": {"sauce": "cream", "cheese": true, "toppings": {"pepperoni": "normal", "mushroom": "normal", "corn": "normal"},
		"season": ["chili", "herbs"]}, "R": {"sauce": "tomato", "cheese": true, "toppings": {"pepper": "normal", "onion": "normal", "olive": "normal"},
		"season": []}}, "bake": 2, "slices": 6, "special": "corn", "difficulty": 11}

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

## Brushes the whole of one half (or both, h == "") with the stroke kind, in rows.
func _brush(w: Work, kind: String, code: int, h: String) -> void:
	var y := -0.95
	while y <= 0.95:
		w.begin_stroke(kind, code)
		var x0 := -1.0 if h != "R" else 0.02
		var x1 := 1.0 if h != "L" else -0.02
		var x := x0
		while x <= x1:
			if Vector2(x, y).length() <= 1.0: w.add_point(x, y)
			x += 0.05
		w.end_stroke()
		y += 0.1

func _run() -> void:
	var r := Shop.rules()
	_check(r.open_energy == 40 and r.shift_size == 5 and r.order_ttl_ms == 86400000 and r.bake_ms == 4000 and r.min_level == 2
		and not r.has("call_energy") and not r.has("drop_refund"),
		"the rules' numbers (SEN-Q-763: 40 Energy opens a shift of 5; 24 hours, 4 s a bake, farm Lv2)")
	_check(r.bake_right == 1 and r.season_amount == "few", "SEN-C-478: one bake is right; a seasoning counts by a few pinches")
	_check(r.sauces == ["tomato", "cream"] and Shop.sauce_code(r, "tomato") == 1 and Shop.sauce_code(r, "cream") == 2
		and Shop.sauce_code(r, null) == 0, "sauce codes follow ingredients.sauces: tomato 1, cream 2")
	_check(Shop.slicing(r) and Shop.boxing(r) and Shop.min_serve_ms(r, 2) == 18000 and Shop.min_serve_ms(r, 1) == 14000,
		"slicing and boxing on (C-440); the server's shortest serve: 8 s + 4 s a bake + 2 s for slicing")

	# The 36 cells (docs/plans/C-437.md).
	_check(Work.cell_at(0.1, 0.05) == 0 and Work.cell_at(-0.5, 0.1) == 12 + 5 and Work.cell_at(0.0, 0.95) == 24 + 3
		and Work.cell_at(0.5, -0.5) == 24 + 10 and Work.cell_at(0.3, -0.3) == 12 + 10 and Work.cell_at(1.2, 0.0) == -1, "a point's cell: ring floor(r·3), sector from +x anticlockwise")
	var left := 0
	for i in 36: if Work.left_cell(i): left += 1
	_check(left == 18 and Work.left_cell(3) and Work.left_cell(8) and not Work.left_cell(2) and not Work.left_cell(9),
		"the left half is sectors 3–8, 18 cells")
	_check(Work.halves_at(0.03) == ["L", "R"] and Work.halves_at(-0.2) == ["L"] and Work.halves_at(0.2) == ["R"],
		"a topping on the line counts on both halves (|x| < 0.06)")

	# Paint to grids.
	var w := Work.new(2)
	_check(w.is_empty() and w.sauce_grid().size() == 36 and w.sauce_grid().all(func(v): return v == 0), "a bare dough: empty grids")
	_brush(w, "sauce", 1, "L")
	var g := w.sauce_grid()
	_check(Shop.cover(g, "L", 1) >= 0.8 and Shop.cover(g, "R", 0) <= 0.12, "the left half brushed with tomato covers it, the right stays bare")
	_check(g.all(func(v): return v is int and v >= 0 and v <= 2), "sauce cells are 0, 1 or 2")
	_brush(w, "sauce", 2, "R")
	g = w.sauce_grid()
	_check(Shop.cover(g, "R", 2) >= 0.8 and Shop.cover(g, "L", 1) >= 0.8, "cream on the right, tomato kept on the left")
	var before := w.sauce_grid()
	w.begin_stroke("sauce", 2)
	for k in 20: w.add_point(-0.9 + k * 0.09, 0.0)
	w.end_stroke()
	_check(w.sauce_grid() != before, "a later stroke covers the earlier sauce")
	w.undo()
	_check(w.sauce_grid() == before, "undo gives back the grid before the stroke")
	_brush(w, "cheese", 0, "L")
	var cg := w.cheese_grid()
	_check(Shop.cover(cg, "L", 1) >= 0.8 and Shop.cover(cg, "R", 1) <= 0.12 and cg.all(func(v): return v == 0 or v == 1), "cheese on the left only")
	var i0 := w.place("pepperoni", -0.4, 0.3, 10.0)
	w.place("pepperoni", -0.5, -0.2)
	w.place("pepperoni", 0.03, 0.5)
	_check(Shop.count_on(w.pieces, "pepperoni", "L") == 3 and Shop.count_on(w.pieces, "pepperoni", "R") == 1, "pieces count per half, the one on the line on both")
	w.move(i0, 0.6, 0.1)
	_check(Shop.count_on(w.pieces, "pepperoni", "L") == 2 and Shop.count_on(w.pieces, "pepperoni", "R") == 2, "a piece dragged across moves halves")
	w.remove(i0)
	_check(w.pieces.size() == 2 and w.points("top").size() == 2, "a piece dragged off the dough is gone")
	w.undo()
	_check(w.pieces.size() == 3, "undo puts it back")
	var copy := Work.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())), 2) as Work
	_check(copy.sauce_grid() == w.sauce_grid() and copy.cheese_grid() == w.cheese_grid() and copy.points("top") == w.points("top"),
		"the snapshot's actions give the same pizza back")
	w.clear()
	_check(w.is_empty() and w.actions.is_empty(), "Clear empties the step")

	# The order card's words.
	var lines := Shop.half_lines(r, HALF_HALF)
	_check(Shop.title(HALF_HALF) == "Half & Half" and lines.size() == 2 and lines[0].text == "Cheese + pepperoni"
		and lines[1].text == "Sauce only" and lines[0].half == "L", "the concept's order: Half & Half, Cheese + pepperoni / Sauce only")
	var whole := HALF_HALF.duplicate(true)
	whole.split = false
	whole.halves.R = whole.halves.L.duplicate(true)
	whole.halves.L.toppings = {"mushroom": "few"}
	whole.halves.L.cheese = false
	whole.halves.L.sauce = "cream"
	_check(Shop.half_lines(r, whole).size() == 1 and Shop.half_lines(r, whole)[0].text == "Cream sauce + a few mushrooms + no cheese"
		and Shop.title(whole) == "Classic", "a whole pizza: one line, the cream, the amount and the missing cheese said")
	_check(Shop.bakes_text(1) == "1 bake" and Shop.bakes_text(2) == "2 bakes", "the bakes chip")
	_check(Shop.slices_text(Shop.slices_wanted(HALF_HALF)) == "6 slices" and Shop.each_side_text(HALF_HALF) == "3 on each side"
		and Shop.each_side_text(whole) == "", "the slices chip and goal: 6 slices, 3 on each side for half and half only")
	var picky := HALF_HALF.duplicate(true)
	picky.personality = "picky"
	_check(Shop.personality_tag(picky) == "Picky" and Shop.personality_tag(HALF_HALF) == "", "Picky shows; easygoing has no tag")
	var hurry := HALF_HALF.duplicate(true)
	hurry.personality = "hurry"
	_check(Shop.patience_ms(r, hurry) == 75000 and Shop.patience_ms(r, HALF_HALF) == 0, "only the hurried customer's patience runs")
	var twist := HALF_HALF.duplicate(true)
	twist.twist = {"after": "sauce", "half": "R", "topping": "mushroom", "amount": "few"}
	_check(Shop.want(twist, "R").toppings == {"mushroom": "few"}, "a changed mind counts in that half's wants (server `wanted`)")

	# Trays.
	var open := Shop.open_toppings(Shop.raw_rules(), 0)
	_check(open == ["pepperoni", "mushroom", "corn"] and Shop.open_toppings(Shop.raw_rules(), 10).has("pepper"), "the novice band's toppings")
	var trays := Shop.trays(r, HALF_HALF, open)
	_check(trays.size() == 5 and trays[0] == {"kind": "sauce", "id": "tomato"} and trays[1].kind == "cheese" and trays[2] == {"kind": "topping", "id": "pepperoni"}
		and trays.slice(3).all(func(t): return t.kind == "topping" and t.id != "pepperoni"), "trays: sauce, cheese, the order's topping, two others")
	# SEN-C-449: what the order asks for is never left out; the decoys stop at six trays (C-435 §3.1).
	var veteran := Shop.open_toppings(Shop.raw_rules(), 50)
	var most := Shop.trays(r, MOST_TRAYS, veteran)
	var asked := Shop.needed(r, MOST_TRAYS)
	_check(asked.size() == 11 and most.size() == 11 and asked.all(func(n): return most.has(n)) and most[0] == {"kind": "sauce", "id": "tomato"},
		"a veteran's order asking for 11 trays (the rules' most): all 11 there, no decoy")
	var whole_most := MOST_TRAYS.duplicate(true)
	whole_most.split = false
	whole_most.halves.R = whole_most.halves.L.duplicate(true)
	var eight := Shop.trays(r, whole_most, Shop.open_toppings(Shop.raw_rules(), 10))
	_check(eight.size() == 8 and eight[6] == {"kind": "season", "id": "chili"} and eight[7] == {"kind": "season", "id": "herbs"},
		"a whole pizza asking for cream, three toppings and both seasonings: 8 trays, the herbs no longer cut at the seventh")
	var three := HALF_HALF.duplicate(true)
	three.halves.L.toppings = {"pepperoni": "normal", "mushroom": "few", "corn": "lots"}
	var six := Shop.trays(r, three, veteran)
	_check(six.size() == 6 and six.slice(5).all(func(t): return t.kind == "topping" and not t.id in ["pepperoni", "mushroom", "corn"]),
		"five trays asked for: one decoy, six in all")
	# SEN-C-481 (T-01, GEN-009): what is on the dough is counted piece by piece, the same for every topping and seasoning,
	# never held at an amount; taken off, the piece and its half count one fewer.
	var counted := Work.new(2)
	for k in 8: counted.place("pineapple", -0.6 + 0.05 * k, 0.2 + 0.03 * k, 0.0)
	for k in 4: counted.place("herbs", 0.4 + 0.05 * k, -0.3, 0.0, "season")
	for k in 9: counted.place("mushroom", 0.3, -0.6 + 0.1 * k, 0.0)
	_check(counted.count("pineapple") == 8 and counted.count("herbs") == 4 and counted.count("mushroom") == 9
		and counted.points("top").size() == 17 and counted.points("season").size() == 4,
		"8 pineapple are 8, 4 herbs 4, 9 mushrooms 9 (past any amount), and so they are sent")
	var on_line := counted.place("herbs", 0.02, 0.6, 0.0, "season")
	_check(counted.count("herbs") == 5 and counted.count("herbs", "L") == 1 and counted.count("herbs", "R") == 5,
		"a pinch on the dividing line is one pinch, counted on both halves as the server counts it")
	counted.remove(on_line)
	var a_pine: int = counted.pieces.filter(func(p): return p.id == "pineapple")[0].i
	counted.remove(a_pine)
	_check(counted.count("pineapple") == 7 and counted.count("pineapple", "L") == 7 and counted.count("herbs") == 4
		and counted.count("herbs", "L") == 0 and counted.points("top").size() == 16, "taking one off: that topping and its half one fewer")
	# SEN-C-481 (GEN-003): the dough starts as a ball, is put on the board and rolled out; kept as it is in the snapshot.
	var ball := Work.new(2)
	_check(ball.dough == Work.BALL and ball.rolled == 0.0 and not ball.is_flat(), "a new pizza is a ball of dough")
	ball.dough = Work.BOARD
	ball.rolled = 0.4
	var kept_ball := Work.from_dict(JSON.parse_string(JSON.stringify(ball.to_dict())), 2) as Work
	_check(kept_ball.dough == Work.BOARD and is_equal_approx(kept_ball.rolled, 0.4), "half rolled out on the board, kept as it was")
	var before_dough := Work.from_dict({"actions": []}, 2) as Work
	var painted_before := Work.from_dict({"actions": [{"k": "top", "id": "corn", "x": 0.1, "y": 0.1, "r": 0.0}], "dough": "ball"}, 2) as Work
	_check(before_dough.is_flat() and painted_before.is_flat() and painted_before.count("corn") == 1,
		"a pizza kept from before the dough is rolled out; one with anything on it is always flat")
	# SEN-C-481 (GEN-004): the sauce goes where the stroke goes; across, down and round are three different pizzas, each
	# streaked its own way (round: along the circle, within about 15° where the brush's later stamps overlap); the drawn
	# way never changes what is painted.
	var across := Work.new(2)
	across.begin_stroke("sauce", 1)
	for k in 17: across.add_point(-0.8 + 0.1 * k, 0.1)
	across.end_stroke()
	var down := Work.new(2)
	down.begin_stroke("sauce", 1)
	for k in 17: down.add_point(0.1, -0.8 + 0.1 * k)
	down.end_stroke()
	var round_and := Work.new(2)
	round_and.begin_stroke("sauce", 1)
	for k in 41: round_and.add_point(0.55 * cos(k * TAU / 40.0), 0.55 * sin(k * TAU / 40.0))
	round_and.end_stroke()
	var ga := across.sauce_grid()
	var gd := down.sauce_grid()
	var gr := round_and.sauce_grid()
	_check(ga != gd and gd != gr and ga != gr and ga.count(0) > 18 and gd.count(0) > 18 and gr.count(0) > 9,
		"across, down and round strokes paint three different pizzas, none filled in")
	var centre := (Work.RASTER / 2) * Work.RASTER + Work.RASTER * 3 / 4
	var way_of := func(w: Work, x: float, y: float) -> Vector2:
		var col := int((x + 1.0) / 2.0 * Work.RASTER)
		var row := int((1.0 - y) / 2.0 * Work.RASTER)
		return w.sauce_way[row * Work.RASTER + col]
	_check(way_of.call(across, 0.0, 0.1).distance_to(Vector2(1, 0)) < 0.01 and way_of.call(down, 0.1, 0.0).distance_to(Vector2(-1, 0)) < 0.01
		and way_of.call(round_and, 0.0, 0.55).distance_to(Vector2(1, 0)) < 0.5 and way_of.call(round_and, 0.55, 0.0).distance_to(Vector2(-1, 0)) < 0.5
		and way_of.call(round_and, 0.39, 0.39).distance_to(Vector2(0, -1)) < 0.5 and way_of.call(down, 0.6, -0.6) == Vector2(1, 0)
		and down.sauce[centre] == 0.0,
		"each sample's streaks go the way the stroke over it went (across, down, round); unpainted ones lie level")
	var back_again := Work.new(2)
	back_again.begin_stroke("sauce", 1)
	for k in 17: back_again.add_point(0.8 - 0.1 * k, 0.1)
	back_again.end_stroke()
	_check(back_again.sauce_grid() == ga and back_again.sauce_raster(1) == across.sauce_raster(1)
		and way_of.call(back_again, 0.0, 0.1).distance_to(Vector2(1, 0)) < 0.01, "a stroke the other way along the same line is the same paint, the same streaks")

	# Slicing (C-440): the guide lines, swipes read as cuts, cuts counted as the server counts them.
	_check(Shop.guide_lines(HALF_HALF) == [90.0, 150.0, 30.0] and Shop.guide_lines({"slices": 4}) == [90.0, 0.0]
		and Shop.guide_lines({"slices": 8}) == [90.0, 135.0, 0.0, 45.0], "guide lines: as many as half the slices, one along the halves' divide")
	_check(Shop.distinct_cuts([0, 1, 2, 60, 120, 179]) == [0.0, 60.0, 120.0] and Shop.slices_of([90, 30, 150]) == 6
		and Shop.slices_of([]) == 0 and Shop.slices_of([90, 92]) == 2, "cuts within 3° are one (server distinctCuts); two slices a line")
	var g6 := Shop.guide_lines(HALF_HALF)
	_check(Shop.cut_of(Vector2(-1.2, 0.0), Vector2(1.2, 0.0), g6) == 0.0 and Shop.cut_of(Vector2(0.1, -1.3), Vector2(-0.05, 1.3), g6) == 90.0
		and Shop.cut_of(Vector2.from_angle(deg_to_rad(204.0)) * 1.2, Vector2.from_angle(deg_to_rad(24.0)) * 1.2, g6) == 30.0,
		"a swipe across is a cut through the centre; within 8° of a guide line it snaps onto it")
	_check(is_equal_approx(Shop.cut_of(Vector2(-1.2, -0.35), Vector2(1.2, 0.35), g6), 16.3), "off the guides: the swipe's own angle, to 0.1°")
	_check(Shop.cut_of(Vector2(0.0, 0.5), Vector2(0.0, -1.3), g6) < 0.0 and Shop.cut_of(Vector2(-1.2, 0.5), Vector2(1.2, 0.5), g6) < 0.0
		and Shop.cut_of(Vector2(-1.3, 0.0), Vector2(-1.0, 0.9), g6) < 0.0, "not a cut: an end on the pizza, a line wide of the middle, one that misses it")
	_check(Shop.can_cut([90.0], 30.0) and not Shop.can_cut([90.0], 92.0) and not Shop.can_cut([0.0], 179.0) and not Shop.can_cut([], -1.0)
		and not Shop.can_cut([0, 22, 45, 67, 90, 112, 135, 157], 10.0), "a new cut is a new line, at most 8")

	# The submission and the save.
	var work := Work.new(2)
	_brush(work, "sauce", 1, "")
	_brush(work, "cheese", 0, "L")
	for k in 4: work.place("pepperoni", -0.5, -0.6 + k * 0.35)
	_brush(work, "cheese", 0, "R")
	var sub := Shop.submission(work, 4200, [[5000, 9150], [9300, 13450]], 15000)
	_check(sub.sauce.size() == 36 and sub.cheese.size() == 36 and sub.toppings.size() == 4 and sub.toppings[0][0] == "pepperoni"
		and sub.toppings.all(func(t): return t[1] < 0.0) and sub.season == [] and sub.bakes == [[5000, 9150], [9300, 13450]]
		and sub.t == {"topped": 4200, "served": 15000} and not sub.has("cuts") and not sub.has("box"),
		"the hand-over's submission without slicing rules: grids, points, bakes and moments; no cuts or box")
	sub = Shop.submission(work, 4200, [[5000, 9150], [9300, 13450]], 15000, r, {"cuts": [90.0, 30.04, 179.97], "sliced": 14000, "boxed": 14600, "sealed": true})
	_check(sub.cuts == [90.0, 30.0, 0.0] and sub.box == {"slices": 6, "sealed": true} and sub.t == {"topped": 4200, "sliced": 14000, "boxed": 14600, "served": 15000},
		"with slicing and boxing (C-440): the cuts to 0.1° on [0, 180), every slice in the sealed box, sliced and boxed")
	sub = Shop.submission(work, 4200, [[5000, 9150], [9300, 13450]], 13000, r, {"cuts": [90.0], "sliced": 12000, "boxed": -1, "sealed": false})
	_check(sub.box == {"slices": 2, "sealed": false} and sub.t == {"topped": 4200, "sliced": 13450, "boxed": 13450, "served": 13450},
		"the moments never go back (a clock off by a little keeps the server's order): sliced, boxed and served after the last bake")
	_check(Shop.doneness(HALF_HALF, 1) == "raw" and Shop.doneness(HALF_HALF, 2) == "right" and Shop.doneness(HALF_HALF, 3) == "over"
		and Shop.doneness(HALF_HALF, 4) == "burnt", "bakes against an order from before that asks for two: raw, right, over, burnt")
	var fresh := HALF_HALF.duplicate(true)
	fresh.erase("bake")
	_check(Shop.bakes_wanted(fresh) == 1 and Shop.bakes_wanted(HALF_HALF) == 2 and Shop.doneness(fresh, 1) == "right"
		and Shop.doneness(fresh, 2) == "over" and Shop.doneness(fresh, 3) == "burnt",
		"SEN-C-478: an order asking for no bakes: one is right, two over, three burnt")
	var shift_farm := {"pizza": {"order": fresh, "shift": {"id": 1, "size": 5, "results": []}}}
	_check(Shop.shift_of(shift_farm).id == 1 and Shop.shift_of({}).is_empty() and Shop.shift_of({"pizza": {"shift": null}}).is_empty(),
		"the shift open read from the save")
	var farm := {"pizza": {"order": HALF_HALF.duplicate(true), "last": {"order_id": 2, "result": "served"}}}
	_check(Shop.order_of(farm).id == 3 and Shop.settled(farm, 3).is_empty(), "an order still open is not settled")
	farm.pizza.order = null
	farm.pizza.last = {"order_id": 3, "result": "served", "tier": "perfect", "coins": 26}
	_check(Shop.order_of(farm).is_empty() and Shop.settled(farm, 3).tier == "perfect" and Shop.settled(farm, 4).is_empty(),
		"the settlement read back from the save for its order only")
	# SEN-C-479: the shift's summary.
	var rows := [{"no": 2, "order_id": 12, "result": "dropped"}, {"no": 1, "order_id": 11, "result": "served", "tier": "great", "coins": 28, "tip": 10}]
	var done := {"pizza": {"last": {"order_id": 12, "no": 2, "result": "dropped"}, "last_shift": {"id": 4, "end": "done", "size": 5,
		"coins": 28, "tip": 10, "results": rows}}}
	var sum := Shop.shift_summary(done)
	_check(sum.id == 4 and sum.coins == 28 and sum.tip == 10 and sum.results.map(func(e): return e.no) == [1, 2]
		and Array(done.pizza.last_shift.results)[0].no == 2, "a shift's summary: its coins and tips, the customers in the order they came, the save untouched")
	_check(Shop.shift_summary({}).is_empty() and Shop.shift_summary({"pizza": {"last_shift": null}}).is_empty(), "no shift ended: no summary")
	var ran_out := {"pizza": {"last": {"order_id": 13, "no": 3, "result": "expired", "at": 5}, "last_shift": {"id": 4, "end": "expired",
		"size": 5, "coins": 28, "tip": 10, "results": rows.duplicate(true)}}}
	sum = Shop.shift_summary(ran_out)
	_check(sum.results.size() == 3 and sum.results[2] == {"no": 3, "order_id": 13, "result": "expired"} and sum.coins == 28,
		"a shift ended by an order running out: that customer added from pizza.last (C-478#24), nothing paid for them")
	ran_out.pizza.last_shift.results.append({"no": 3, "order_id": 13, "result": "expired"})
	_check(Shop.shift_summary(ran_out).results.size() == 3, "a summary that already lists them: not twice")
	ran_out.pizza.last_shift.end = "closed"
	ran_out.pizza.last_shift.results = rows.duplicate(true)
	_check(Shop.shift_summary(ran_out).results.size() == 2, "a shop closed by leaving: only those who were served or let go")
	print("PIZZA_SHOP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
