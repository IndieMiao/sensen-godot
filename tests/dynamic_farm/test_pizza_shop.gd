extends SceneTree
## C-439 / C-440: the pizza shift's client logic (modules/dynamic_farm/pizza_shop.gd, pizza_work.gd), headless. The
## rules as the client reads them (SEN-Q-697's numbers from dynamic_farm.json, slicing and boxing on), the 36 cells as
## SEN-C-437 defines them, the paint and pieces adding up to the grids and points the server takes (undo and a snapshot
## round trip give the same), the trays on the bench (SEN-C-480: every one the player has, not the order's), SEN-C-481's
## piece counts (every piece once, by its half; T-01), the dough's states and the strokes' ways (GEN-003, GEN-004), the
## lines a cut snaps onto and a swipe read as a cut the way the server counts cuts, the submission's shape and timings,
## and reading a settled order back from the save. SEN-C-478: the shop opened for 40 Energy a shift of 5, an order asking for no bakes (one is right),
## a seasoning's pinches counted as the toppings' pieces, the shift's next customer waiting in the save. SEN-C-479: the
## shift's summary read from the save (a customer whose order ran out added from `pizza.last`, C-478#24). SEN-C-483 (the
## owner's SEN-Q-768, plan one): the brick oven's model as the server's bakeModel (one shared case), the turn record as
## the server checks it (also with a long frame while turning), every customer's patience and mood, the submission's bake.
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

## The server's bakeRefusal on a bake record (server/src/parcels/pizza.ts): in min_ms–max_ms, at most max_points,
## moments rising from 0 within the bake, from [0, 0] no two points faster apart than max_turn_dps (+1°).
func _turns_ok(ov: Dictionary, rec: Dictionary) -> bool:
	var dur := int(rec.out_ms) - int(rec.in_ms)
	if dur < int(ov.min_ms) - 250 or dur > int(ov.max_ms) + 250 or rec.turns.size() > int(ov.max_points): return false
	var t0 := 0
	var a0 := 0.0
	for p in rec.turns:
		if int(p[0]) <= t0 or int(p[0]) > dur: return false
		if absf(float(p[1]) - a0) > float(ov.max_turn_dps) * (int(p[0]) - t0) / 1000.0 + 1.0: return false
		t0 = int(p[0])
		a0 = float(p[1])
	return true

## The fastest turning between two points of a record (from [0, 0]), °/s.
func _fastest(turns: Array) -> float:
	var most := 0.0
	var t0 := 0
	var a0 := 0.0
	for p in turns:
		most = maxf(most, absf(float(p[1]) - a0) * 1000.0 / maxi(1, int(p[0]) - t0))
		t0 = int(p[0])
		a0 = float(p[1])
	return most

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

## SEN-C-505: what the server's sauce part makes of `shares` for half `h` wanting `code`: each cell's share (a share of
## FULL_SHARE or more counts as the whole cell) weighed by the cell's area on the dough's face (its ring's: 1/9, 3/9 and
## FACE² − 4/9), out of the half's.
func _area(shares: Array, code: int, h: String) -> float:
	var ring := [1.0 / 9.0, 3.0 / 9.0, Work.FACE * Work.FACE - 4.0 / 9.0]
	var sum := 0.0
	var all := 0.0
	for i in 36:
		if Work.left_cell(i) != (h == "L"): continue
		var s := float(shares[code - 1][i])
		sum += (1.0 if s >= 0.9 else s) * ring[i / 12]
		all += ring[i / 12]
	return sum / all

## What the picture says: the share of half `h`'s face samples `painted(point)` takes.
func _seen(painted: Callable, h: String) -> float:
	var on := 0
	var hit := 0
	for i in Work.RASTER * Work.RASTER:
		var p := Work.sample_point(i)
		if p.length() > Work.FACE or (p.x < 0.0) != (h == "L"): continue
		on += 1
		if painted.call(p): hit += 1
	return float(hit) / on

## A dough with tomato on every sample `painted(point)` says, straight into the raster.
func _painted(painted: Callable) -> Work:
	var w := Work.new(2)
	for i in Work.RASTER * Work.RASTER:
		if painted.call(Work.sample_point(i)): w.sauce[i] = 1.0
	return w

func _run() -> void:
	var r := Shop.rules()
	_check(r.open_energy == 40 and r.shift_size == 5 and r.order_ttl_ms == 86400000 and r.bake_ms == 4000 and r.min_level == 1
		and not r.has("call_energy") and not r.has("drop_refund"),
		"the rules' numbers (SEN-Q-763: 40 Energy opens a shift of 5; 24 hours, 4 s a bake, open from farm Lv1: SEN-Q-1231)")
	_check(Shop.short_shift(r) == {"size": 3, "energy": 24} and Shop.open_cost(r, true) == 24 and Shop.open_cost(r, false) == 40,
		"SEN-C-774 (R45): the rules' short shift: 3 customers for 24 Energy; a full shift still 40")
	var no_short := Shop.raw_rules().duplicate(true)
	no_short.pizza.erase("short_shift")
	var bad_short := Shop.raw_rules().duplicate(true)
	bad_short.pizza.short_shift = {"size": 3}
	_check(Shop.short_shift(Shop.parse_rules(no_short)).is_empty() and Shop.open_cost(Shop.parse_rules(no_short), true) == 40
		and Shop.short_shift(Shop.parse_rules(bad_short)).is_empty(),
		"SEN-C-774: rules without a (well-formed) short shift: none, and opening costs the full 40")
	_check(r.bake_right == 1 and r.season_amount == "few", "SEN-C-478: one bake is right; a seasoning counts by a few pinches")
	_check(r.sauces == ["tomato", "cream", "pesto"] and Shop.sauce_code(r, "tomato") == 1 and Shop.sauce_code(r, "cream") == 2
		and Shop.sauce_code(r, "pesto") == 3 and Shop.sauce_code(r, null) == 0,
		"sauce codes follow ingredients.sauces: tomato 1, cream 2, SEN-C-781's pesto 3")
	_check(Shop.slicing(r) and Shop.boxing(r) and Shop.min_serve_ms(r, {"bake": {}}) == 13000
		and Shop.min_serve_ms(r, {"bakes": [[0, 1], [2, 3]]}) == 18000,
		"slicing and boxing on (C-440); the server's shortest serve: 8 s + 3 s in the oven (SEN-C-483; a kept submission's 4 s a bake) + 2 s for slicing")
	_brick_oven(r)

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
	_check(_count(w, "pepperoni", "L") == 3 and _count(w, "pepperoni", "R") == 1, "pieces count per half, the one on the line on both")
	w.move(i0, 0.6, 0.1)
	_check(_count(w, "pepperoni", "L") == 2 and _count(w, "pepperoni", "R") == 2, "a piece dragged across moves halves")
	w.remove(i0)
	_check(w.pieces.size() == 2 and w.points("top").size() == 2, "a piece dragged off the dough is gone")
	w.undo()
	_check(w.pieces.size() == 3, "undo puts it back")
	var copy := Work.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())), 2) as Work
	_check(copy.sauce_grid() == w.sauce_grid() and copy.cheese_grid() == w.cheese_grid() and copy.points("top") == w.points("top"),
		"the snapshot's actions give the same pizza back")
	# SEN-C-753: a piece the cheese is spread over is under it (sent as 1, kept through a snapshot); moved, it is on top.
	var layered := Work.new(2)
	var mush := layered.place("mushroom", 0.5, 0.0)
	var pep := layered.place("pepperoni", -0.5, 0.0)
	layered.begin_stroke("cheese")
	for k in 9: layered.add_point(0.3 + 0.05 * k, 0.0)
	layered.end_stroke()
	var back := Work.from_dict(JSON.parse_string(JSON.stringify(layered.to_dict())), 2) as Work
	_check(layered.under_cheese(mush) and not layered.under_cheese(pep) and layered.points("top")[0] == ["mushroom", 0.5, 0.0, 1]
		and layered.points("top")[1][3] == 0 and back.points("top") == layered.points("top"),
		"SEN-C-753: the mushroom under the cheese is sent as under; the pepperoni beside it on top; the same read back")
	layered.move(mush, 0.6, 0.1)
	_check(not layered.under_cheese(mush), "SEN-C-753: a piece moved again lies on top")
	w.clear()
	_check(w.is_empty() and w.actions.is_empty(), "Clear empties the step")
	_sauce_shares()

	# The order (SEN-C-480: the customer says it, pizza_talk.gd; test_pizza_talk.gd).
	_check(Shop.slices_text(Shop.slices_wanted(HALF_HALF)) == "6 slices" and Shop.slices_text(1) == "1 slice", "the slices said as a count")
	_check(Shop.dish_name(HALF_HALF.merged({"name": "Pepperoni / Margherita"})) == "Pepperoni / Margherita" and Shop.dish_name(HALF_HALF) == "",
		"the dish's name from the order (SEN-C-478); none on an order from before")
	var hurry := HALF_HALF.duplicate(true)
	hurry.personality = "hurry"
	# SEN-Q-768: every customer: 105 s + 6 s a topping kind + 10 s for half and half; hurried × 0.7; the order's own first.
	_check(Shop.patience_ms(r, HALF_HALF) == 121000 and Shop.patience_ms(r, hurry) == 84700, "everyone's patience: 105 + 6 + 10 s; hurried × 0.7")
	var kept := HALF_HALF.duplicate(true)
	kept.patience_ms = 90000
	_check(Shop.patience_ms(r, kept) == 90000, "the order's own patience_ms comes first")
	_check(Shop.mood_of(r, HALF_HALF, 60500) == "happy" and Shop.mood_of(r, HALF_HALF, 60501) == "calm"
		and Shop.mood_of(r, HALF_HALF, 90750) == "calm" and Shop.mood_of(r, HALF_HALF, 121000) == "impatient"
		and Shop.mood_of(r, HALF_HALF, 121001) == "angry", "the mood by the share used: ≤ 50% happy, ≤ 75% calm, ≤ 100% impatient, then angry")
	var second := HALF_HALF.duplicate(true)
	second.no = 2
	_check(Shop.patience_elapsed(r, second, 10000) == 6400 and Shop.patience_elapsed(r, HALF_HALF, 10000) == 10000
		and Shop.patience_elapsed(r, second, 1000) == 0 and Shop.mood_of(r, second, 64100) == "happy" and Shop.mood_of(r, second, 64101) == "calm",
		"SEN-C-483#12: from the shift's second customer the first 3.6 s do not count (the server's grace_ms)")
	var spoke := second.duplicate(true)
	spoke.talk_ms = 8000
	var first_spoke := HALF_HALF.duplicate(true)
	first_spoke.talk_ms = 1200
	_check(Shop.patience_elapsed(r, spoke, 10000) == 2000 and Shop.patience_elapsed(r, spoke, 7000) == 0
		and Shop.patience_elapsed(r, first_spoke, 10000) == 8800 and Shop.mood_of(r, spoke, 68500) == "happy"
		and Shop.mood_of(r, spoke, 68501) == "calm", "SEN-C-504: from when the customer started ordering (talk_ms), first or not; no grace then")
	_check(int(r.patience.talk_max_ms) == 12000 and Shop.talk_ms(r, 8000) == 8000 and Shop.talk_ms(r, 30000) == 12000
		and Shop.talk_ms(r, -5) == 0 and Shop.talk_ms({"patience": {}}, 8000) == -1,
		"SEN-C-504: the moment reported never later than talk_max_ms (12 s); none without it")
	var no_walk := {"patience": {"talk_max_ms": 12000}}
	_check(int(r.patience.walk_max_ms) == 20000 and Shop.talk_ms(r, 13300, 10300) == 13300 and Shop.talk_ms(r, 40000, 10300) == 22300
		and Shop.talk_ms(r, 59000, 45000) == 32000 and Shop.first_ms(r, 45000) == 20000 and Shop.first_ms(r, -5) == 0
		and Shop.first_ms(no_walk, 9000) == 0 and Shop.talk_ms(no_walk, 21000, 10000) == 12000,
		"SEN-C-647: talk_max_ms after the first line (the walk in not counted), the first line at most walk_max_ms (20 s); none: from the counter")
	var twist := HALF_HALF.duplicate(true)
	twist.twist = {"after": "sauce", "half": "R", "topping": "mushroom", "amount": "few"}
	_check(Shop.want(twist, "R").toppings == {"mushroom": "few"}, "a changed mind counts in that half's wants (server `wanted`)")

	# The trays on the bench (SEN-C-480, GEN-008): every one the pizza level has opened (SEN-C-753: one a level, only in the
	# shop), in the rules' order, whatever the order.
	var raw := Shop.raw_rules()
	_check(Shop.open_of(raw, "toppings", 1) == ["pepperoni", "mushroom"] and Shop.open_of(raw, "sauces", 1) == ["tomato"]
		and Shop.open_of(raw, "seasonings", 3).is_empty() and Shop.open_of(raw, "toppings", 2) == ["pepperoni", "mushroom", "corn"]
		and Shop.open_of(raw, "sauces", 5) == ["tomato", "cream"] and Shop.open_of(raw, "seasonings", 4) == ["chili"],
		"SEN-C-753: level 1 the tomato sauce, pepperoni and mushroom; corn at 2, the cream sauce at 5, chili at 4")
	var trays := Shop.bench(r, HALF_HALF, raw, 1)
	_check(trays == [{"kind": "sauce", "id": "tomato"}, {"kind": "cheese", "id": "mozzarella"}, {"kind": "topping", "id": "pepperoni"},
		{"kind": "topping", "id": "mushroom"}], "a level-1 bench: the sauce, the cheese, the two toppings")
	var plain := HALF_HALF.duplicate(true)
	plain.halves.L.toppings = {}
	_check(Shop.bench(r, plain, raw, 1) == trays, "the same bench whatever the order asks for: nothing told by which trays are there")
	var skilled := Shop.bench(r, HALF_HALF, raw, 8)
	_check(skilled.size() == 11 and skilled[1] == {"kind": "sauce", "id": "cream"} and skilled[2].kind == "cheese"
		and skilled.slice(-2) == [{"kind": "season", "id": "chili"}, {"kind": "season", "id": "herbs"}], "a level-8 bench: 11 trays")
	# SEN-C-449: a level-10 bench has every tray, the 11 the largest order asks for among them.
	var most := Shop.bench(r, MOST_TRAYS, raw, 10)
	var wanted := most.filter(func(t): return Shop.asks(MOST_TRAYS, t.kind, t.id))
	_check(most.size() == 13 and wanted.size() == 11 and most[0] == {"kind": "sauce", "id": "tomato"}, "a level-10 bench: 13 trays, the order's 11 among them")
	var early := HALF_HALF.duplicate(true)
	early.halves.R.sauce = "cream"
	_check(Shop.bench(r, early, raw, 1).has({"kind": "sauce", "id": "cream"}), "what an order asks for is there even before its level")
	# SEN-C-753: the pizza level, the recipes known at the start, the hint while an ingredient has had fewer than 3 uses,
	# what a level up opened.
	var lv1 := {"pizza": {"level": 1, "uses": {"pepperoni": 2, "cheese": 3}}}
	_check(Shop.level_of(lv1) == 1 and Shop.level_of({}) == 1 and Shop.known_recipes(r, lv1) == ["margherita", "pepperoni"]
		and Shop.hints(r, lv1, "pepperoni") and not Shop.hints(r, lv1, "mozzarella") and Shop.hints(r, lv1, "mushroom"),
		"SEN-C-753: level 1 knows Margherita and Pepperoni; pepperoni hinted after 2 uses, the cheese not after 3")
	_check(Shop.opened_between(raw, 1, 3) == ["pepper", "corn"] or Shop.opened_between(raw, 1, 3) == ["corn", "pepper"],
		"SEN-C-753: from level 1 to 3 the corn and the peppers open")
	_check(Shop.recipes_between(r, 1, 2) == ["sunny_day", "golden_hour"] and Shop.next_xp(r, 1) == 40 and Shop.next_xp(r, 10) == 735
		and Shop.next_xp(r, 20) == -1, "SEN-C-753: level 2 brings two recipes; 40 XP to level 2; SEN-C-781: on past 10, none past 20")
	_check(Shop.placement(r, "mushroom") == {"where": "even", "layer": "under", "apart": true} and Shop.placement(r, "tomato").is_empty(),
		"SEN-C-753: each topping's placement from the rules; the sauce has none")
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
	var work := Work.new(r.sauces.size())
	_brush(work, "sauce", 1, "")
	_brush(work, "cheese", 0, "L")
	for k in 4: work.place("pepperoni", -0.5, -0.6 + k * 0.35)

	# Slicing (C-440): the lines a cut snaps onto, swipes read as cuts, cuts counted as the server counts them.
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
	var baked := {"in_ms": 5000, "out_ms": 13450, "turns": [[100, 12.5], [200, 30.0]]}
	var sub := Shop.submission(work, 4200, baked, 15000)
	_check(sub.sauce.size() == 36 and sub.cheese.size() == 36 and sub.toppings.size() == 4 and sub.toppings[0][0] == "pepperoni"
		and sub.toppings.all(func(t): return t[1] < 0.0) and sub.season == [] and sub.bake == baked and not sub.has("bakes")
		and sub.t == {"topped": 4200, "served": 15000} and not sub.has("cuts") and not sub.has("box")
		and sub.sauce_share == work.sauce_shares() and sub.sauce_share.size() == r.sauces.size(),
		"the hand-over's submission without slicing rules: grids and each sauce's shares (SEN-C-505), points, the bake (SEN-C-483) and moments; no cuts or box")
	sub = Shop.submission(work, 4200, baked, 15000, r, {"cuts": [90.0, 30.04, 179.97], "sliced": 14000, "boxed": 14600, "sealed": true})
	_check(sub.cuts == [90.0, 30.0, 0.0] and sub.box == {"slices": 6, "sealed": true} and sub.t == {"topped": 4200, "sliced": 14000, "boxed": 14600, "served": 15000},
		"with slicing and boxing (C-440): the cuts to 0.1° on [0, 180), every slice in the sealed box, sliced and boxed")
	sub = Shop.submission(work, 4200, baked, 13000, r, {"cuts": [90.0], "sliced": 12000, "boxed": -1, "sealed": false})
	_check(sub.box == {"slices": 2, "sealed": false} and sub.t == {"topped": 4200, "sliced": 13450, "boxed": 13450, "served": 13450},
		"the moments never go back (a clock off by a little keeps the server's order): sliced, boxed and served after the bake out")
	var fresh := HALF_HALF.duplicate(true)
	fresh.erase("bake")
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
	_second_batch(r)
	print("PIZZA_SHOP checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## SEN-C-781: the second batch on the client: the new ingredients' trays by level (the cheese crust after the cheese; after
## the oven only its own), how each goes on, the step after the oven from level 11, drawn strokes in the work (moved by
## their middle, under the cheese, undone and kept through a snapshot) and in the submission, the codex's shop looks.
func _second_batch(r: Dictionary) -> void:
	var raw := Shop.raw_rules()
	var at := func(lv: int) -> Array: return Shop.bench(r, {}, raw, lv).map(func(t): return t.id)
	var opened := []
	for lv in range(11, 21): opened.append(Array(at.call(lv)).filter(func(id): return not at.call(lv - 1).has(id)) + Array(Shop.bench(r, {}, raw, lv, true))
		.map(func(t): return t.id).filter(func(id): return not Shop.bench(r, {}, raw, lv - 1, true).map(func(t): return t.id).has(id)))
	_check(opened == [["basil"], ["bacon"], ["pesto"], ["cheese_crust"], ["shrimp"], ["parmesan"], ["arugula"], ["burrata"], ["balsamic"], ["truffle"]],
		"levels 11–20 open one each: basil, bacon, pesto, the cheese crust, shrimp, parmesan, arugula, burrata, balsamic, truffle")
	var twenty := Shop.bench(r, {}, raw, 20)
	_check(twenty.size() == 17 and twenty[3] == {"kind": "cheese", "id": "mozzarella"} and twenty[4] == {"kind": "crust", "id": "cheese_crust"}
		and not twenty.any(func(t): return t.kind == "after"), "a level-20 bench before the oven: 17 trays, the crust after the cheese, nothing for after the oven")
	_check(Shop.bench(r, {}, raw, 20, true).map(func(t): return t.id) == ["basil", "parmesan", "arugula", "burrata", "balsamic", "truffle"]
		and Shop.bench(r, {}, raw, 10, true).is_empty(), "after the oven: only what goes on then (none before level 11)")
	_check(not Shop.after_step(raw, 10) and Shop.after_step(raw, 11), "the step after the oven from level 11")
	_check(Shop.gesture_of(r, "bacon") == "line" and Shop.gesture_of(r, "cheese_crust") == "line" and Shop.gesture_of(r, "balsamic") == "line"
		and Shop.gesture_of(r, "parmesan") == "spread" and Shop.gesture_of(r, "truffle") == "spread" and Shop.gesture_of(r, "basil") == "dot"
		and Shop.gesture_of(r, "pepperoni") == "dot", "drawn: bacon, the crust, the balsamic; scattered: parmesan, truffle; the rest a tap a piece")
	_check(Shop.whole_only(r, "burrata") and Shop.whole_only(r, "cheese_crust") and not Shop.whole_only(r, "basil"),
		"the whole-pizza shapes: burrata in the middle, the crust round it")
	_check(Shop.item_name("pesto") == "Pesto" and Shop.item_name("cheese_crust") == "Cheese crust" and Shop.item_name("balsamic") == "Balsamic",
		"the new trays' names")
	var w := Work.new(3)
	var strip := w.begin_line("bacon", -0.8, 0.3)
	for k in 6: w.add_line_point(-0.8 + 0.12 * (k + 1), 0.3)
	w.end_line()
	var dot := w.begin_line("bacon", 0.5, 0.5)
	w.end_line()
	_check(w.pieces.size() == 1 and w.count("bacon", "L") == 1 and w.count("bacon", "R") == 0 and is_equal_approx(float(w.pieces[0].x), -0.44),
		"a drawn strip is one piece, its half by its middle; a press that never moved is no stroke")
	_check(w.strokes().size() == 1 and w.strokes()[0].pts.size() == 7 and w.strokes()[0].under == 0 and dot == strip + 1,
		"sent as a stroke of its points, on the cheese")
	_brush(w, "cheese", 0, "L")
	_check(w.strokes()[0].under == 1, "cheese spread over the strip's middle: under the cheese")
	w.move(strip, -0.44, -0.2)
	_check(is_equal_approx(float(w.strokes()[0].pts[0][1]), -0.2) and is_equal_approx(float(w.strokes()[0].pts[6][1]), -0.2)
		and w.strokes()[0].under == 0, "moved by its middle, every point alike, on top again")
	var kept := Work.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())), 3) as Work
	_check(kept.strokes() == w.strokes(), "the snapshot gives the strokes back")
	w.undo()
	_check(is_equal_approx(float(w.strokes()[0].pts[0][1]), 0.3), "undo takes the move back")
	# A ring drawn round the rim with a finger's close points: kept whole (thinned past LINE_POINTS), not under cheese
	# spread only in the middle, never moved off the pizza; at most MAX_LINES strokes.
	var rim := Work.new(3)
	var ring := rim.begin_line("cheese_crust", 0.0, 0.95)
	for k in range(1, 151): rim.add_line_point(cos(PI * 0.5 + k * TAU * 0.95 / 150.0) * 0.95, sin(PI * 0.5 + k * TAU * 0.95 / 150.0) * 0.95)
	rim.end_line()
	var swept := 0.0
	var pts: Array = rim.strokes()[0].pts
	for j in range(1, pts.size()): swept += wrapf(atan2(pts[j][1], pts[j][0]) - atan2(pts[j - 1][1], pts[j - 1][0]), -PI, PI)
	_check(pts.size() <= Work.LINE_POINTS and rad_to_deg(absf(swept)) > 320.0, "a ring round the rim kept whole (%d points, %d°)" % [pts.size(), rad_to_deg(absf(swept))])
	rim.begin_stroke("cheese", 0)
	for k in 9: rim.add_point(-0.3 + 0.075 * k, 0.0)
	rim.end_stroke()
	_check(rim.strokes()[0].under == 0 and rim.piece_at(0.0, 0.0) == -1 and rim.piece_at(0.0, -0.93) == ring,
		"the ring is not under the cheese in the middle, and taken by its rim, not the pizza's middle")
	_check(not rim.move_fits(ring, 0.1, 0.0) and rim.move_fits(ring, 0.0, 0.0), "a ring moved off the pizza does not fit")
	var many := Work.new(3)
	for k in Work.MAX_LINES + 1:
		many.begin_line("bacon", -0.5, -0.9 + 0.07 * k)
		many.add_line_point(-0.2, -0.9 + 0.07 * k)
		many.end_line()
	_check(many.strokes().size() == Work.MAX_LINES, "at most %d strokes on a pizza" % Work.MAX_LINES)
	w.place("basil", 0.3, 0.3, 0.0, "after")
	var sub := Shop.submission(w, 4200, {"in_ms": 5000, "out_ms": 13450, "turns": []}, 15000)
	_check(sub.after == [["basil", 0.3, 0.3]] and sub.lines.size() == 1 and sub.lines[0].id == "bacon" and sub.toppings.is_empty(),
		"the submission: what went on after the oven (no cheese side) and the strokes apart from the toppings")
	var farm := {"pizza": {"recipes": {}}}
	for id in r.recipes:
		if int(r.recipes[id].level) <= 5 and r.recipes[id].get("hidden") != true: farm.pizza.recipes[id] = {"learned": true}
	_check(Shop.known_counts(r, farm) == {"regular": 12, "hidden": 0} and Shop.looks_earned(r, farm) == ["neon_sign"]
		and Shop.looks_earned(r, farm, {"regular": 3}).is_empty(), "12 recipes known: the neon sign (10); 3 of them just found: not before")
	for id in ["critics_fire", "harbor_night", "grand_finale"]: farm.pizza.recipes[id] = {"learned": true}
	_check(Shop.looks_earned(r, farm) == ["neon_sign", "critic_award"], "the three hidden recipes: the critic's award")

## SEN-C-483: the brick oven on the client.
## SEN-C-505 (the owner's SEN-Q-812, area_weighted): each sauce's share of every cell, which the server weighs by area.
func _sauce_shares() -> void:
	var bare := Work.new(2).sauce_shares()
	_check(bare.size() == 2 and bare.all(func(g): return g.size() == 36 and g.all(func(v): return v == 0.0)), "a bare dough: no share")
	var shapes := {"only the centre ring": func(p: Vector2): return p.length() < 1.0 / 3.0,
		"2/3 of the face, its edge bare": func(p: Vector2): return p.length() < sqrt(2.0 / 3.0) * Work.FACE,
		"a disc to 0.8": func(p: Vector2): return p.length() < 0.8,
		"2/3 painted from one side": func(p: Vector2): return p.x < 0.27}
	for what: String in shapes:
		var sh := _painted(shapes[what]).sauce_shares()
		var ok := true
		for h in ["L", "R"]: ok = ok and absf(_area(sh, 1, h) - _seen(shapes[what], h)) < 0.03
		_check(ok, "%s: the score is the share of the face painted (%.3f / %.3f, %.3f / %.3f)" % [what, _area(sh, 1, "L"),
			_seen(shapes[what], "L"), _area(sh, 1, "R"), _seen(shapes[what], "R")])
	var centre := _painted(shapes["only the centre ring"]).sauce_shares()
	_check(absf(_area(centre, 1, "L") - 1.0 / 9.0 / (Work.FACE * Work.FACE)) < 0.02, "only the centre ring: about 1/9 of the pizza, not a third")
	var face := _painted(func(p: Vector2): return p.length() < Work.FACE + 0.01).sauce_shares()
	_check(_area(face, 1, "L") == 1.0 and _area(face, 1, "R") == 1.0, "V-1790: the face painted to its light edge, the dough's edge bare: the whole score")
	# V-1790's strokes: rows across inside 0.78 and a ring along 0.83, none over the dough's edge.
	var ringed := Work.new(2)
	var y := -0.75
	while y <= 0.76:
		ringed.begin_stroke("sauce", 1)
		var half_w := sqrt(0.78 * 0.78 - y * y)
		var x := -half_w
		while x <= half_w:
			ringed.add_point(x, y); x += 0.05
		ringed.end_stroke()
		y += 0.15
	ringed.begin_stroke("sauce", 1)
	for k in 73: ringed.add_point(0.83 * cos(TAU * k / 72.0), 0.83 * sin(TAU * k / 72.0))
	ringed.end_stroke()
	var rs := ringed.sauce_shares()
	_check(_area(rs, 1, "L") == 1.0 and _area(rs, 1, "R") == 1.0, "brushed up to the light edge, not over it: the whole score (%.3f, %.3f)"
		% [_area(rs, 1, "L"), _area(rs, 1, "R")])
	var w := Work.new(2)
	_brush(w, "sauce", 1, "")
	var full := w.sauce_shares()
	_check(_area(full, 1, "L") == 1.0 and _area(full, 1, "R") == 1.0 and full[1].all(func(v): return v == 0.0),
		"brushed all over: every cell full, the whole score")
	w.begin_stroke("sauce", 2)
	for k in 20: w.add_point(-0.9 + k * 0.09, 0.0)
	w.end_stroke()
	var both := w.sauce_shares()
	var most_one := true
	for i in 36: most_one = most_one and float(both[0][i]) + float(both[1][i]) <= 1.001
	_check(most_one and both[1].any(func(v): return v > 0.0) and _area(both, 1, "L") < 1.0,
		"cream over tomato: a sample counts for one sauce only, the tomato under it gives way")
	_check(Work.from_dict(JSON.parse_string(JSON.stringify(w.to_dict())), 2).sauce_shares() == both, "the snapshot's actions give the same shares")

func _brick_oven(r: Dictionary) -> void:
	var ov: Dictionary = r.oven
	_check(int(ov.min_ms) == 3000 and int(ov.max_ms) == 60000 and int(ov.sectors) == 8 and int(ov.hand_dps) == 180
		and int(ov.max_turn_dps) == 270 and int(ov.max_points) == 300 and int(ov.done_points) == 12 and int(ov.even_points) == 8,
		"the oven's rules as the server reads them (3–60 s, 8 sectors, hand 180°/s, server 270°/s, 300 points, 12 + 8)")
	# The same case as server/test/parcels/pizza.test.ts: flare, shift and turning; the model must agree.
	var oven := {"side": 180, "strength": 0.8, "width": 0.1, "ms": 9000, "flares": [[3000, 2000]], "shift": [5000, -120]}
	var m := Shop.bake_model(ov, oven, [[100, 10], [500, 60], [2000, 200], [4000, 200], [4600, 350]], 9500)
	_check(absf(float(m.mean) - 115.185709) < 1e-5 and absf(float(m.spread) - 0.281694) < 1e-5 and int(m.points) == 15
		and absf(float(m.sectors[0]) - 131.8876) < 1e-3 and absf(float(m.sectors[4]) - 100.6992) < 1e-3,
		"the client's bake model gives the server's numbers for the shared case (mean %.4f, spread %.4f, %d points)" % [m.mean, m.spread, m.points])
	var still := Shop.bake_model(ov, {"side": 180, "strength": 0.4, "width": 0.15, "ms": 10000, "flares": []}, [], 10000)
	_check(roundi(float(still.spread) * 100) == 36 and int(still.points) == 15, "a novice pizza not turned for 10 s: 36% apart, 15 of 20")
	_check(Shop.turn_at([[100, 10.0], [300, 30.0]], 50) == 5.0 and Shop.turn_at([[100, 10.0], [300, 30.0]], 200) == 20.0
		and Shop.turn_at([[100, 10.0], [300, 30.0]], 900) == 30.0, "the turn record read as the server reads it: from [0, 0], straight between, still after")
	_check(Shop.look_of(30, 0.1) == "raw" and Shop.look_of(80, 0.1) == "baked" and Shop.look_of(95, 0.1) == "right"
		and Shop.look_of(120, 0.1) == "over" and Shop.look_of(130, 0.1) == "burnt", "the pizza's finish by its doneness against the green zone")
	var legacy := Shop.oven_of(r, {"id": 1})
	_check(float(legacy.strength) == 0.4 and int(legacy.ms) == 10000 and legacy.flares.is_empty(), "an order without an oven bakes on the first band's")
	# The run on the peel: in at 2000, the finger asks for 360° at once, the pizza follows at 180°/s; the record ticks every
	# 100 ms while it turns and keeps the server's speed; out at 7000.
	var run := Shop.OvenRun.new(ov, oven)
	run.push(2000)
	run.steer(360.0)
	var t := 2000
	while t < 7000:
		t += 16
		run.update(t)
	run.pull(7000)
	var rec := run.record()
	var ok: bool = rec.in_ms == 2000 and rec.out_ms == 7000 and not rec.turns.is_empty()
	var t0 := 0.0
	var a0 := 0.0
	for p in rec.turns:
		ok = ok and float(p[0]) > t0 and float(p[0]) <= 5000.0 and absf(float(p[1]) - a0) <= 270.0 * (float(p[0]) - t0) / 1000.0 + 1.0
		t0 = float(p[0])
		a0 = float(p[1])
	_check(ok and run.turn > 85.0 and run.turn < 95.0, "the finger's 360° is followed at 180°/s, at most 90° behind it: a record the server takes (%d points)" % rec.turns.size())
	_check(absf(float(run.bake.mean()) - float(Shop.bake_model(ov, oven, rec.turns, 5000).mean)) < 3.0,
		"the live bake and the record's bake come out close (the record is the live turning at 100 ms ticks)")
	# Turning the whole 60 s keeps to 300 points: every other one goes and the spacing doubles.
	var long := Shop.OvenRun.new(ov, oven)
	long.push(0)
	var at := 0
	while at < 59000:
		at += 50
		long.steer(20.0)
		long.update(at)
	long.pull(59000)
	_check(long.record().turns.size() < 300 and long.spacing > 100, "a minute of turning stays under 300 points (%d, every %d ms)" % [long.record().turns.size(), long.spacing])
	# C-483#54: a long frame while turning (one of 200 ms among 16 ms ones; every frame 265 ms), the finger at 170°/s:
	# the turning is spread over the frame's ticks, so the record keeps the server's speed and the live bake its model.
	for case in [{"frames": [16, 200], "label": "one 200 ms frame"}, {"frames": [265], "label": "every frame 265 ms"}]:
		var lag := Shop.OvenRun.new(ov, oven)
		lag.push(1000)
		var lt := 1000
		var i := 0
		while lt < 9000:
			var f: int = case.frames[1] if case.frames.size() > 1 and i == 60 else case.frames[0]
			i += 1
			lag.steer(170.0 * f / 1000.0)
			lt += f
			lag.update(lt)
		lag.pull(lt)
		var lrec := lag.record()
		_check(_turns_ok(ov, lrec), "%s while turning: a record the server takes (fastest %d°/s, %d points)"
			% [case.label, roundi(_fastest(lrec.turns)), lrec.turns.size()])
		_check(absf(float(lag.bake.mean()) - float(Shop.bake_model(ov, oven, lrec.turns, lrec.out_ms - lrec.in_ms).mean)) < 3.0,
			"%s: the live bake and the record's bake come out close" % case.label)
	# V-1768: the server refuses a bake shorter than min_ms (bad_bake_time, 250 ms slack): 1.3 s is one; 3 s is not.
	for case in [[1332, false], [int(ov.min_ms), true]]:
		var short := Shop.OvenRun.new(ov, oven)
		short.push(2000)
		short.steer(90.0)
		short.update(2000 + int(case[0]))
		short.pull(2000 + int(case[0]))
		_check(_turns_ok(ov, short.record()) == case[1], "out after %d ms: %s" % [case[0], "taken" if case[1] else "refused by the server's bakeRefusal"])
	var still_run := Shop.OvenRun.new(ov, oven)
	still_run.push(1000)
	still_run.update(9000)
	still_run.pull(9000)
	_check(still_run.record() == {"in_ms": 1000, "out_ms": 9000, "turns": []}, "not turned: an empty record")
	quit(1 if failures else 0)

## How many of one topping count on half h.
static func _count(w: Work, id: String, h: String) -> int:
	return w.pieces.filter(func(p): return p.id == id and Work.halves_at(float(p.x)).has(h)).size()
