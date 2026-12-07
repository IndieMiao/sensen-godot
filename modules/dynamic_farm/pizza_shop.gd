extends RefCounted
## The North Beach Pizzeria's shift on the client (C-439; SEN-C-431): what the portrait page (pizza_shift.gd) needs of
## SEN-C-437's pizza commands, kept apart from the page so it can be checked headless.
##   - the rules' `pizza` section as the client reads it (Energy to open the shop for a shift of customers, order time,
##     bake time …; SEN-C-478);
##   - the order the server generated (`farm.pizza.order`): what each half wants (the customer says it, SEN-C-480's
##     pizza_talk.gd);
##   - Work (pizza_work.gd): the pizza being made on this device and the cells and points SEN-C-437 judges;
##   - the trays on the bench: every ingredient the player has, never what the order asks for (SEN-C-480, GEN-008); nothing
##     on them says how far the pizza has got (SEN-C-481, GEN-009; the grade is the server's, C-435 §1.5);
##   - slicing and boxing (SEN-C-440): the order's lines a cut snaps onto, a swipe read as a cut, the cuts counted as the
##     server counts them;
##   - the submission `pizza_serve` takes and how a reply settles a served order (`farm.pizza.last`).
## The order and the reward are never worked out here: only the server generates and settles (SEN-C-437 §4).

const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const HALVES := ["L", "R"]
const CELLS := Work.CELLS
const RASTER := Work.RASTER
## Cuts within this many degrees are one cut; the server takes at most MAX_CUTS (SEN-C-437 SAME_CUT_DEG, MAX_CUTS).
const SAME_CUT_DEG := 3.0
const MAX_CUTS := 8
## A swipe is a cut when both its ends are off the pizza (C-435 §5: from outside the rim across to outside it), it
## passes the centre within CENTRE_REACH (the server only takes lines through the centre: the swipe is snapped onto
## one), and it is snapped onto a guide line within GUIDE_SNAP_DEG. In dough radii and degrees.
const RIM_OUT := 0.92
const CENTRE_REACH := 0.3
const GUIDE_SNAP_DEG := 8.0

## Player-visible words (PM's C-45 final, C-439#15 / #16; slices C-440#10).
const TOPPING_NAMES := {"pepperoni": "Pepperoni", "mushroom": "Mushroom", "corn": "Corn", "pepper": "Pepper", "onion": "Onion",
	"pineapple": "Pineapple", "olive": "Olive", "tomato_slice": "Tomato slice"}
const SEASONING_NAMES := {"chili": "Chili", "herbs": "Herbs"}
const SAUCE_NAMES := {"tomato": "Sauce", "cream": "Cream sauce"}
const TIER_NAMES := {"perfect": "Perfect!", "great": "Great!", "okay": "Okay", "bad": "Not quite"}
const LINES := {"slices": "%d slices", "slice": "1 slice"}

static var _rules := {}
static var _raw := {}

# ---------------------------------------------------------------- rules
## The rules' `pizza` section with what the client reads, ints made ints; {} without a pizzeria.
static func rules() -> Dictionary:
	if _rules.is_empty(): _rules = parse_rules(raw_rules())
	return _rules

static func parse_rules(raw: Variant) -> Dictionary:
	var p = raw.get("pizza") if raw is Dictionary else null
	if not p is Dictionary: return {}
	var ing = p.get("ingredients")
	if not ing is Dictionary or not ing.get("sauces") is Dictionary or not ing.get("toppings") is Dictionary: return {}
	var out := {}
	for k in ["min_level", "open_energy", "shift_size", "order_ttl_ms", "bake_ms", "min_serve_base_ms", "slice_extra_ms", "max_toppings",
			"max_season"]:
		var v = p.get(k)
		if not (v is float or v is int) or v < 0: return {}
		out[k] = int(v)
	# SEN-C-478: an order no longer asks for a number of bakes (this many is right); each seasoning wanted counts by this
	# amount's pinches, as the toppings do.
	out.bake_right = int(p.get("bake_right", 1))
	out.season_amount = str(p.get("season_amount", "few"))
	out.steps = Array(p.get("steps", [])).map(func(s): return str(s))
	out.sauces = Array(ing.sauces.keys())
	out.toppings = Array(ing.toppings.keys())
	out.seasonings = Array(ing.get("seasonings", {}).keys()) if ing.get("seasonings") is Dictionary else []
	out.amounts = {}
	for a in ["few", "normal", "lots"]:
		var r = p.get("amounts", {}).get(a)
		if not r is Array or r.size() != 2: return {}
		out.amounts[a] = [int(r[0]), int(r[1])]
	out.personalities = p.get("personalities", {}) if p.get("personalities") is Dictionary else {}
	return out

## The rules file as read (the bands and ingredient levels the trays need), once.
static func raw_rules() -> Dictionary:
	if _raw.is_empty():
		var raw = JSON.parse_string(FileAccess.get_file_as_string(RULES_PATH)) if FileAccess.file_exists(RULES_PATH) else null
		_raw = raw if raw is Dictionary else {}
	return _raw

## Tests swap the rules in (and back with {} to read the file again).
static func use_rules(r: Dictionary) -> void:
	_rules = r

## The server's shortest time from the call to the serve for this many bakes (minServeMs).
static func min_serve_ms(r: Dictionary, bakes: int) -> int:
	return int(r.min_serve_base_ms) + bakes * int(r.bake_ms) + (int(r.slice_extra_ms) if r.steps.has("slices") else 0)

## Slicing and boxing are on when the rules' steps list them (the server scores only the steps listed, SEN-C-440).
static func slicing(r: Dictionary) -> bool:
	return Array(r.get("steps", [])).has("slices")

static func boxing(r: Dictionary) -> bool:
	return Array(r.get("steps", [])).has("box")

## The sauce's grid value (1 for the first of `ingredients.sauces`, …); 0 for none.
static func sauce_code(r: Dictionary, sauce: Variant) -> int:
	return 0 if sauce == null else r.sauces.find(str(sauce)) + 1

# ---------------------------------------------------------------- the save's pizzeria
## The shop's record in the save (`farm.pizza`), {} before the first customer.
static func state_of(farm: Dictionary) -> Dictionary:
	return farm.get("pizza") if farm.get("pizza") is Dictionary else {}

## The shift open (`pizza.shift`, SEN-C-478: one Energy charge for `shift_size` customers), {} when none.
static func shift_of(farm: Dictionary) -> Dictionary:
	var s = state_of(farm).get("shift")
	return s if s is Dictionary and int(s.get("id", 0)) >= 1 else {}

## The customer waiting (`pizza.order`), {} when none. In an open shift the server has the next one waiting as soon as
## the last is served or let go.
static func order_of(farm: Dictionary) -> Dictionary:
	var o = state_of(farm).get("order")
	return o if o is Dictionary and int(o.get("id", 0)) >= 1 else {}

## The last settled order (`pizza.last`), {} when none.
static func last_of(farm: Dictionary) -> Dictionary:
	var l = state_of(farm).get("last")
	return l if l is Dictionary and int(l.get("order_id", 0)) >= 1 else {}

## The last shift's summary (`pizza.last_shift`, SEN-C-478) for the shift's summary card (SEN-C-479), {} when none:
## its end (done, closed, expired), its coins (tips in them) and tips, and each customer's end in the order they came
## ({no, order_id, result: served | dropped | expired, tier, coins, tip}). A shift ended by an order running out lists
## that customer too, from `pizza.last`: the server's summary leaves them out (C-478#24).
static func shift_summary(farm: Dictionary) -> Dictionary:
	var s = state_of(farm).get("last_shift")
	if not s is Dictionary or int(s.get("id", 0)) < 1: return {}
	var out: Dictionary = s.duplicate(true)
	var rows: Array = Array(out.get("results", [])).filter(func(e): return e is Dictionary)
	var l := last_of(farm)
	if str(out.get("end", "")) == "expired" and str(l.get("result", "")) == "expired" and int(l.get("no", 0)) >= 1 \
			and not rows.any(func(e): return int(e.get("order_id", 0)) == int(l.order_id)):
		rows.append({"no": int(l.no), "order_id": int(l.order_id), "result": "expired"})
	rows.sort_custom(func(a, b): return int(a.get("no", 0)) < int(b.get("no", 0)))
	out.results = rows
	out.coins = int(out.get("coins", 0))
	out.tip = int(out.get("tip", 0))
	return out

## The settlement of order `id` when the save already has it (a lost reply, a retry, a stale screen: SEN-C-437 §给客户端),
## else {}: no order open any more and `last` is this order.
static func settled(farm: Dictionary, id: int) -> Dictionary:
	if not order_of(farm).is_empty() and int(order_of(farm).id) == id: return {}
	var l := last_of(farm)
	return l if int(l.get("order_id", 0)) == id else {}

# ---------------------------------------------------------------- the order
## What half `h` wants, the mind changed after the sauce counted in (server `wanted`).
static func want(order: Dictionary, h: String) -> Dictionary:
	var half: Dictionary = order.get("halves", {}).get(h, {})
	var out := {"sauce": half.get("sauce"), "cheese": half.get("cheese") == true, "toppings": {}, "season": []}
	if half.get("toppings") is Dictionary: out.toppings = half.toppings.duplicate()
	if half.get("season") is Array: out.season = half.season.duplicate()
	var twist = order.get("twist")
	if twist is Dictionary and str(twist.get("half", "")) == h: out.toppings[str(twist.topping)] = str(twist.amount)
	return out

static func split(order: Dictionary) -> bool:
	return order.get("split") == true

## The dish's name (SEN-C-478, GEN-002: from what is on it; shown only once the pizza is handed over); "" for an order
## from before it.
static func dish_name(order: Dictionary) -> String:
	return str(order.get("name", ""))

## The bakes the order wants: an order from before SEN-C-478 says how many; a new one does not, and the rules' bake_right
## (one) is right.
static func bakes_wanted(order: Dictionary) -> int:
	return int(order.get("bake", rules().get("bake_right", 1)))

## The slices the order wants (4, 6 or 8; the customer says how many, SEN-C-440).
static func slices_wanted(order: Dictionary) -> int:
	return int(order.get("slices", 6))

static func slices_text(n: int) -> String:
	return LINES.slice if n == 1 else LINES.slices % n

## How long this customer waits before the score drops (the hurried one's `limit_ms`), 0 for no limit.
static func patience_ms(r: Dictionary, order: Dictionary) -> int:
	var x = r.personalities.get(str(order.get("personality", "")))
	return int(x.get("limit_ms", 0)) if x is Dictionary else 0

## Whether any half of the order (its change of mind too) asks for this ingredient.
static func asks(order: Dictionary, kind: String, id: String) -> bool:
	for h: String in HALVES:
		var w := want(order, h)
		match kind:
			"sauce": if w.sauce != null and str(w.sauce) == id: return true
			"cheese": if w.cheese: return true
			"topping": if w.toppings.has(id): return true
			"season": if w.season.has(id): return true
	return false

## The trays on the prep bench (GEN-003, GEN-008: the bins the player has, never only what the order asks for): every
## sauce, the cheese, every topping and every seasoning open at `served` customers (SEN-C-437 bands), in the rules' order;
## what an order asks for that is not open yet (an order from before) is there too. The bench slides when they do not
## fit (SEN-C-449).
static func bench(r: Dictionary, order: Dictionary, raw_rules: Dictionary, served: int) -> Array:
	var out: Array = []
	for group: Array in [["sauce", "sauces"], ["cheese", ""], ["topping", "toppings"], ["season", "seasonings"]]:
		if group[0] == "cheese":
			out.append({"kind": "cheese", "id": "mozzarella"})
			continue
		var open := open_of(raw_rules, group[1], served)
		for id: String in r.get(group[1], []):
			if open.has(id) or asks(order, group[0], id): out.append({"kind": group[0], "id": id})
	return out

## The ingredients of a group (`sauces`, `toppings`, `seasonings`) a player at `served` customers has (SEN-C-437 bands; the
## server refuses other toppings as `bad_topping`).
static func open_of(raw_rules: Dictionary, group: String, served: int) -> Array:
	var p = raw_rules.get("pizza", {})
	var bands: Array = p.get("bands", [])
	var at := 0
	for i in bands.size(): if served >= int(bands[i][1]): at = i
	var names := bands.slice(0, at + 1).map(func(b): return str(b[0]))
	var out: Array = []
	var ing: Dictionary = p.get("ingredients", {}).get(group, {})
	for id in ing:
		if names.has(str(ing[id])): out.append(str(id))
	return out

## The share of half `h` (its 18 cells) a grid has at `value` (0 counts any non-zero value as itself).
static func cover(grid: Array, h: String, value: int) -> float:
	var n := 0
	for i in CELLS:
		if Work.left_cell(i) != (h == "L"): continue
		if (value == 0 and int(grid[i]) != 0) or (value != 0 and int(grid[i]) == value): n += 1
	return n / 18.0

## The amount each seasoning wanted is counted by (SEN-C-478, T-01: every pinch counts, as the toppings' pieces do); an
## order from before (it says its bakes) takes one pinch, as the server still scores it.
static func season_amount(r: Dictionary, order: Dictionary) -> String:
	return "" if order.has("bake") else str(r.get("season_amount", "few"))

# ---------------------------------------------------------------- slicing (SEN-C-440)
## How far apart two cut lines are, in degrees on [0, 180) (a line's angle and its opposite are the same line).
static func line_dist(a: float, b: float) -> float:
	var d := fmod(absf(a - b), 180.0)
	return minf(d, 180.0 - d)

## The cuts as the server counts them (distinctCuts): each line once, those within SAME_CUT_DEG of one counted dropped.
static func distinct_cuts(cuts: Array) -> Array:
	var out: Array = []
	var sorted := cuts.map(func(c): return fposmod(float(c), 180.0))
	sorted.sort()
	for c: float in sorted:
		if not out.any(func(x): return line_dist(x, c) <= SAME_CUT_DEG): out.append(c)
	return out

## The slices the cuts make: two per line through the centre (server sliceScore); 0 uncut.
static func slices_of(cuts: Array) -> int:
	return distinct_cuts(cuts).size() * 2

## The lines a cut snaps onto for the order's slices (C-435 §5): evenly spaced, one along the halves' divide (90°), which a
## half and half order needs and the server's ideal for it keeps. Not drawn (T-05: no target shown); a cut near one is put
## on it.
static func guide_lines(order: Dictionary) -> Array:
	var k := maxi(1, slices_wanted(order) / 2)
	return range(k).map(func(j): return fposmod(90.0 + j * 180.0 / k, 180.0))

## A swipe from `a` to `b` (dough coordinates, radius 1) read as a cut: its line's angle in [0, 180), snapped onto a
## guide line when near one; -1 when it is not a cut (an end on the pizza, or the line wide of the centre).
static func cut_of(a: Vector2, b: Vector2, guides: Array) -> float:
	if a.length() < RIM_OUT or b.length() < RIM_OUT: return -1.0
	var d := b - a
	if d.length() < 1.0: return -1.0
	var along := -a.dot(d) / d.length_squared()
	if along < 0.0 or along > 1.0 or absf(a.cross(d)) / d.length() > CENTRE_REACH: return -1.0
	var deg := fposmod(rad_to_deg(atan2(d.y, d.x)), 180.0)
	for g in guides:
		if line_dist(deg, float(g)) < GUIDE_SNAP_DEG: return float(g)
	return fposmod(snappedf(deg, 0.1), 180.0)

## A new cut adds a line: not one already cut (within SAME_CUT_DEG) and not past the server's most.
static func can_cut(cuts: Array, deg: float) -> bool:
	return deg >= 0.0 and cuts.size() < MAX_CUTS and not cuts.any(func(c): return line_dist(float(c), deg) <= SAME_CUT_DEG)

## The part of the straight segment `a`–`b` inside the circle of radius `r` about the pizza's centre (dough coordinates):
## [from, to], or [] when it misses the circle (C-482: a swipe not yet a cut is previewed as this straight line).
static func clip_to(a: Vector2, b: Vector2, r: float) -> Array:
	var d := b - a
	var aa := d.length_squared()
	if aa < 1e-9: return []
	var bb := a.dot(d)
	var disc := bb * bb - aa * (a.length_squared() - r * r)
	if disc <= 0.0: return []
	var root := sqrt(disc)
	var t0 := maxf(0.0, (-bb - root) / aa)
	var t1 := minf(1.0, (-bb + root) / aa)
	return [a + d * t0, a + d * t1] if t0 < t1 else []

# ---------------------------------------------------------------- serving
## The submission `pizza_serve` takes (SEN-C-437 §4.4): grids, points, the bakes and the moments, ms after the call;
## with the rules `r` slicing and boxing (SEN-C-440), the cuts, the box (every slice in, sealed or not) and when the
## pizza went into the box and was sealed (`cut`: {cuts, sliced, boxed, sealed}). The moments go in the server's order
## (topped, the bakes, sliced, boxed, served): a later one is never put before an earlier one.
static func submission(work: Work, topped: int, bakes: Array, served: int, r := {}, cut := {}) -> Dictionary:
	var out := {"sauce": work.sauce_grid(), "cheese": work.cheese_grid(), "toppings": work.points("top"), "season": work.points("season"),
		"bakes": bakes.map(func(b): return [int(b[0]), int(b[1])]), "t": {"topped": topped}}
	var at := topped
	for b in bakes: at = maxi(at, int(b[1]))
	var cuts: Array = Array(cut.get("cuts", [])).map(func(c): return fposmod(snappedf(float(c), 0.1), 180.0))
	if slicing(r):
		out.cuts = cuts
		at = maxi(at, int(cut.get("sliced", at)))
		out.t.sliced = at
	if boxing(r):
		out.box = {"slices": slices_of(cuts), "sealed": cut.get("sealed", false) == true}
		at = maxi(at, int(cut.get("boxed", at)))
		out.t.boxed = at
	out.t.served = maxi(at, served)
	return out

## How the bake count lands against the order (C-434 §1.4: right, one off, two or more off): "raw", "right", "over",
## "burnt" for over by two or more. Used by the heat gauge and the pizza's look.
static func doneness(order: Dictionary, bakes: int) -> String:
	var want_n := bakes_wanted(order)
	if bakes < want_n: return "raw"
	if bakes == want_n: return "right"
	return "over" if bakes == want_n + 1 else "burnt"
