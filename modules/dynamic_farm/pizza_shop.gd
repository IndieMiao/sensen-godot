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
##   - the submission `pizza_serve` takes and how a reply settles a served order (`farm.pizza.last`);
##   - SEN-C-483 (owner's SEN-Q-768, plan one): the brick oven's model (Bake, the server's bakeModel: 8 sectors, the fire
##     on one side of the order's own oven) and the turning on the peel recorded as the server takes it (OvenRun); the
##     customer's patience and mood, which only set the tip.
## The order and the reward are never worked out here: only the server generates and settles (SEN-C-437 §4).

const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
## C-750: the rules in use (the server's when it sent them).
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")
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
	"pineapple": "Pineapple", "olive": "Olive", "tomato_slice": "Tomato slice", "bacon": "Bacon", "shrimp": "Shrimp"}
const SEASONING_NAMES := {"chili": "Chili", "herbs": "Herbs"}
const SAUCE_NAMES := {"tomato": "Sauce", "cream": "Cream sauce", "pesto": "Pesto"}
## SEN-C-781 (the author's draft for PM's C-45 final): what goes on after the oven, and the cheese crust.
const AFTER_NAMES := {"basil": "Basil", "parmesan": "Parmesan", "arugula": "Arugula", "burrata": "Burrata", "balsamic": "Balsamic",
	"truffle": "Truffle"}
const CRUST_NAMES := {"cheese_crust": "Cheese crust"}
const TIER_NAMES := {"perfect": "Perfect!", "great": "Great!", "okay": "Okay", "bad": "Not quite"}
## SEN-Q-768: the customer's mood at the hand-over (the server's MOODS), by the share of their patience used.
const MOODS := ["happy", "calm", "impatient", "angry"]
## The brick oven's target doneness (the server's OVEN_TARGET).
const OVEN_TARGET := 100.0
const LINES := {"slices": "%d slices", "slice": "1 slice"}

static var _rules := {}
static var _rules_generation := -1

# ---------------------------------------------------------------- rules
## The rules' `pizza` section with what the client reads, ints made ints; {} without a pizzeria.
static func rules() -> Dictionary:
	if _rules.is_empty() or _rules_generation != RulesSource.generation:
		_rules = parse_rules(raw_rules())
		_rules_generation = RulesSource.generation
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
	# SEN-C-781: what goes on after the oven, and the cheese crust (rules from before them have neither).
	out.after = Array(ing.get("after", {}).keys()) if ing.get("after") is Dictionary else []
	out.crust = Array(ing.get("crust", {}).keys()) if ing.get("crust") is Dictionary else []
	out.amounts = {}
	for a in ["few", "normal", "lots"]:
		var r = p.get("amounts", {}).get(a)
		if not r is Array or r.size() != 2: return {}
		out.amounts[a] = [int(r[0]), int(r[1])]
	out.personalities = p.get("personalities", {}) if p.get("personalities") is Dictionary else {}
	# SEN-C-483: the patience (only the tip) and the brick oven, as the server reads them.
	out.patience = p.get("patience", {}) if p.get("patience") is Dictionary else {}
	out.oven = p.get("oven", {}) if p.get("oven") is Dictionary else {}
	out.bands = Array(p.get("bands", [])).map(func(b): return str(b[0]) if b is Array and not b.is_empty() else "")
	# SEN-C-753: the pizza skill, the recipes, the traits the clues are said by and each ingredient's placement.
	for k in ["skill", "orders", "recipes", "traits", "placement"]:
		out[k] = p.get(k) if p.get(k) is Dictionary else {}
	# SEN-C-781: the codex's shop looks.
	out.looks = Array(p.get("looks", [])).filter(func(l): return l is Dictionary and str(l.get("id", "")) != "") if p.get("looks") is Array else []
	# SEN-C-774 (R45): the 3-customer short shift's size and Energy, {} without one.
	var ss = p.get("short_shift")
	out.short_shift = {}
	if ss is Dictionary and (ss.get("size") is float or ss.get("size") is int) and (ss.get("energy") is float or ss.get("energy") is int) \
			and ss.size >= 1 and ss.energy >= 0:
		out.short_shift = {"size": int(ss.size), "energy": int(ss.energy)}
	return out

## The rules' short shift (SEN-C-774): {size, energy}, {} when the rules have none.
static func short_shift(r: Dictionary) -> Dictionary:
	return r.get("short_shift") if r.get("short_shift") is Dictionary else {}

## What opening a shift takes (SEN-C-774): the short shift's Energy when short and the rules have one, else open_energy.
static func open_cost(r: Dictionary, short: bool) -> int:
	var ss := short_shift(r)
	return int(ss.energy) if short and not ss.is_empty() else int(r.get("open_energy", 0))

## The rules table in use as read (the bands and ingredient levels the trays need; C-750: ParcelRulesSource).
static func raw_rules() -> Dictionary:
	return RulesSource.raw()

## Tests swap the rules in (and back with {} to read the rules in use again).
static func use_rules(r: Dictionary) -> void:
	_rules = r
	_rules_generation = RulesSource.generation

## The server's shortest time from the call to the serve for this submission (minServeMs): a brick-oven bake counts the
## oven's least time, a submission kept from before SEN-C-483 its bakes.
static func min_serve_ms(r: Dictionary, sub: Dictionary) -> int:
	var oven_ms := int(r.get("oven", {}).get("min_ms", 3000)) if sub.get("bake") is Dictionary \
		else Array(sub.get("bakes", [])).size() * int(r.bake_ms)
	return int(r.min_serve_base_ms) + oven_ms + (int(r.slice_extra_ms) if r.steps.has("slices") else 0)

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
	var out := {"sauce": half.get("sauce"), "cheese": half.get("cheese") == true, "toppings": {}, "season": [], "after": {},
		"crust": half.get("crust") == true}
	if half.get("toppings") is Dictionary: out.toppings = half.toppings.duplicate()
	if half.get("season") is Array: out.season = half.season.duplicate()
	if half.get("after") is Dictionary: out.after = half.after.duplicate()
	var twist = order.get("twist")
	if twist is Dictionary and str(twist.get("half", "")) == h: out.toppings[str(twist.topping)] = str(twist.amount)
	return out

static func split(order: Dictionary) -> bool:
	return order.get("split") == true

## The dish's name (SEN-C-478, GEN-002: from what is on it; shown only once the pizza is handed over); "" for an order
## from before it.
static func dish_name(order: Dictionary) -> String:
	return str(order.get("name", ""))

## The slices the order wants (4, 6 or 8; the customer says how many, SEN-C-440).
static func slices_wanted(order: Dictionary) -> int:
	return int(order.get("slices", 6))

static func slices_text(n: int) -> String:
	return LINES.slice if n == 1 else LINES.slices % n

## How long this customer is patient (SEN-Q-768, the server's patienceMs): the order's own `patience_ms`; an order made
## before it by the rules: base + each topping kind + a half and half, × the personality's patience_mult (hurried 0.7).
static func patience_ms(r: Dictionary, order: Dictionary) -> int:
	if int(order.get("patience_ms", 0)) > 0: return int(order.patience_ms)
	var pt: Dictionary = r.get("patience", {})
	if pt.is_empty(): return 0
	var kinds := {}
	for h in HALVES:
		var half = order.get("halves", {}).get(h)
		if half is Dictionary and half.get("toppings") is Dictionary:
			for id in half.toppings: kinds[str(id)] = true
	if order.get("twist") is Dictionary: kinds[str(order.twist.get("topping", ""))] = true
	var t := float(pt.get("base_ms", 0)) + kinds.size() * float(pt.get("per_topping_ms", 0)) + (float(pt.get("split_ms", 0)) if split(order) else 0.0)
	var x = r.personalities.get(str(order.get("personality", "")))
	return roundi(t * (float(x.get("patience_mult", 1.0)) if x is Dictionary else 1.0))

## The time that counts against the patience `elapsed` ms after the order's `at` (the server's patienceElapsed): from
## when the customer had said their order (the order's `talk_ms`, `pizza_talk`; SEN-C-504, the owner's SEN-Q-811
## start_on_talk, from their last line since SEN-C-637); an order never said to have been spoken: from the shift's second customer on, less the rules'
## grace_ms (SEN-C-483#12).
static func patience_elapsed(r: Dictionary, order: Dictionary, elapsed: int) -> int:
	if order.has("talk_ms"): return maxi(0, elapsed - int(order.talk_ms))
	var grace := int(r.get("patience", {}).get("grace_ms", 0)) if int(order.get("no", 1)) > 1 else 0
	return maxi(0, elapsed - grace)

## When the customer has said their order `elapsed` ms after the order's `at`, the moment `pizza_talk` reports (SEN-C-504):
## never later than the rules' talk_max_ms after their first line `first` ms after the `at` (SEN-C-647: the walk in not
## counted; the first line itself at most the rules' walk_max_ms), as the server takes it; -1 when the rules have none
## (no `pizza_talk`).
static func talk_ms(r: Dictionary, elapsed: int, first := 0) -> int:
	var most = r.get("patience", {}).get("talk_max_ms")
	if not (most is float or most is int): return -1
	return clampi(elapsed, 0, first_ms(r, first) + int(most))

## The first line's moment `pizza_talk` reports (SEN-C-647), `first` ms after the order's `at`: at most the rules'
## walk_max_ms, as the server takes it (0 without it: talk_max_ms from reaching the counter).
static func first_ms(r: Dictionary, first: int) -> int:
	return clampi(first, 0, int(r.get("patience", {}).get("walk_max_ms", 0)))

## The customer's mood `elapsed` ms after reaching the counter (the server's moodOf): happy, calm, impatient, angry.
static func mood_of(r: Dictionary, order: Dictionary, elapsed: int) -> String:
	var t := patience_ms(r, order)
	if t <= 0: return ""
	var share := float(patience_elapsed(r, order, elapsed)) / t
	var lines: Array = r.get("patience", {}).get("moods", [0.5, 0.75, 1.0])
	for i in lines.size():
		if share <= float(lines[i]): return MOODS[i]
	return MOODS[MOODS.size() - 1]

## Whether any half of the order (its change of mind too) asks for this ingredient.
static func asks(order: Dictionary, kind: String, id: String) -> bool:
	for h: String in HALVES:
		var w := want(order, h)
		match kind:
			"sauce": if w.sauce != null and str(w.sauce) == id: return true
			"cheese": if w.cheese: return true
			"topping": if w.toppings.has(id): return true
			"season": if w.season.has(id): return true
			"after": if w.after.has(id): return true
			"crust": if w.crust: return true
	return false

## The trays on the prep bench (GEN-003, GEN-008: the bins the player has, never only what the order asks for): every
## sauce, the cheese, every topping and every seasoning open at the pizza `level` (SEN-C-753: one more a level, only in
## the shop: nothing from the farm's bag or store), in the rules' order; what an order asks for that is not open yet (an
## order from before) is there too. The bench slides when they do not fit (SEN-C-449). SEN-C-781: the cheese crust after
## the cheese; with `after` the trays of the step after the oven instead (only what goes on after the oven).
static func bench(r: Dictionary, order: Dictionary, raw_rules: Dictionary, level: int, after := false) -> Array:
	var out: Array = []
	var groups: Array = [["after", "after"]] if after else [["sauce", "sauces"], ["cheese", ""], ["crust", "crust"], ["topping", "toppings"],
		["season", "seasonings"]]
	for group: Array in groups:
		if group[0] == "cheese":
			out.append({"kind": "cheese", "id": "mozzarella"})
			continue
		var open := open_of(raw_rules, group[1], level)
		for id: String in r.get(group[1], []):
			if open.has(id) or asks(order, group[0], id): out.append({"kind": group[0], "id": id})
	return out

## The rules' ingredient groups (SEN-C-781: `after`, what goes on after the oven, and `crust`, the cheese crust).
const GROUPS := ["sauces", "toppings", "seasonings", "after", "crust"]

## The ingredients of a group (`sauces`, `toppings`, `seasonings`, `after`, `crust`) open at the pizza `level` (SEN-C-753:
## each opens at its level in the rules; the server refuses others as `bad_topping`).
static func open_of(raw_rules: Dictionary, group: String, level: int) -> Array:
	var p = raw_rules.get("pizza", {})
	var out: Array = []
	var ing = p.get("ingredients", {}).get(group, {}) if p is Dictionary else {}
	if not ing is Dictionary: return out
	for id in ing:
		var at = ing[id]
		if (at is float or at is int) and int(at) <= level: out.append(str(id))
	return out

## The level an ingredient opens at (99 when the rules have none).
static func item_level(raw_rules: Dictionary, id: String) -> int:
	var ing = raw_rules.get("pizza", {}).get("ingredients", {})
	if not ing is Dictionary: return 99
	for group in GROUPS:
		var g = ing.get(group, {})
		if g is Dictionary and g.has(id): return int(g[id])
	return 99

# ---------------------------------------------------------------- the pizza skill (SEN-C-753)
## The pizza level in the save (`pizza.level`, settled when a shift closes), at least 1.
static func level_of(farm: Dictionary) -> int:
	return maxi(1, int(state_of(farm).get("level", 1)))

static func xp_of(farm: Dictionary) -> float:
	return float(state_of(farm).get("xp", 0.0))

## The XP the next level needs in all, -1 at the batch's top level.
static func next_xp(r: Dictionary, level: int) -> int:
	var table: Array = r.get("skill", {}).get("xp", [])
	if level >= int(r.get("skill", {}).get("max_level", 1)) or level - 1 >= table.size(): return -1
	return int(table[level - 1])

## The recipes known (those at the start and those found out): ids in the rules' order.
static func known_recipes(r: Dictionary, farm: Dictionary) -> Array:
	var logs: Dictionary = recipe_logs(farm)
	return Array(r.get("recipes", {}).keys()).filter(func(id): return knows(r, logs, id))

static func knows(r: Dictionary, logs: Dictionary, id: String) -> bool:
	var rec = r.get("recipes", {}).get(id)
	if not rec is Dictionary: return false
	return rec.get("start") == true or (logs.get(id) is Dictionary and logs[id].get("learned") == true)

## The save's recipe records (`pizza.recipes`: learned, the combinations tried and how many were right, made, best).
static func recipe_logs(farm: Dictionary) -> Dictionary:
	var l = state_of(farm).get("recipes")
	return l if l is Dictionary else {}

## How many served pizzas an ingredient has been on (`pizza.uses`; the cheese is `cheese`).
static func uses_of(farm: Dictionary, id: String) -> int:
	var u = state_of(farm).get("uses")
	return int(u.get(id, 0)) if u is Dictionary else 0

## The dashed placement hint shows while an ingredient has been on fewer served pizzas than the rules' hint_uses (3):
## only by what is in hand, never by what the order asks for (SEN-C-745 call 19).
static func hints(r: Dictionary, farm: Dictionary, id: String) -> bool:
	return uses_of(farm, "cheese" if id == "mozzarella" else id) < int(r.get("skill", {}).get("hint_uses", 0))

## An ingredient's placement (the rules' `placement.by`): {where: even | inner | outer, layer: under | over, apart}; {} for
## the sauces and the cheese (spread over the face).
static func placement(r: Dictionary, id: String) -> Dictionary:
	var by = r.get("placement", {}).get("by", {})
	return by.get(id, {}) if by is Dictionary and by.get(id) is Dictionary else {}

## The ingredients the levels from `from` (exclusive) to `to` opened, in the rules' order (the level-up card).
static func opened_between(raw_rules: Dictionary, from: int, to: int) -> Array:
	var out: Array = []
	for group in GROUPS:
		for id in open_of(raw_rules, group, to):
			if item_level(raw_rules, id) > from: out.append(id)
	return out

## The recipes a level up made orderable (their level from `from` exclusive to `to`).
static func recipes_between(r: Dictionary, from: int, to: int) -> Array:
	return Array(r.get("recipes", {}).keys()).filter(func(id):
		var lv := int(r.recipes[id].get("level", 99))
		return lv > from and lv <= to)

static func recipe_name(r: Dictionary, id: String) -> String:
	return str(r.get("recipes", {}).get(id, {}).get("name", id.capitalize()))

## The order's kind (SEN-C-753): plain, named, guess or variant (an order from before is plain).
static func kind_of(order: Dictionary) -> String:
	var k := str(order.get("kind", "plain"))
	return k if k in ["plain", "named", "guess", "variant"] else "plain"

## Any ingredient's name as the trays show it.
static func item_name(id: String) -> String:
	if id == "mozzarella" or id == "cheese": return "Mozzarella"
	for names: Dictionary in [TOPPING_NAMES, SEASONING_NAMES, SAUCE_NAMES, AFTER_NAMES, CRUST_NAMES]:
		if names.has(id): return str(names[id])
	return id.capitalize()

# ---------------------------------------------------------------- the second batch (SEN-C-781)
## How an ingredient goes on (the rules' `placement.by` gesture): "dot" a tap a piece, "spread" a drag scattering it, "line"
## a drag drawing it (one stroke a piece: bacon, the balsamic, the crust); the sauces and the cheese are spread as before.
static func gesture_of(r: Dictionary, id: String) -> String:
	var g := str(placement(r, id).get("gesture", ""))
	return g if g in ["spread", "line"] else "dot"

## The step after the oven (SEN-C-781: from level 11, every order the same, whether it wants anything there or not):
## anything that goes on after the oven is open at the pizza `level`.
static func after_step(raw_rules: Dictionary, level: int) -> bool:
	return not open_of(raw_rules, "after", level).is_empty()

## A whole-pizza shape (right in the middle, a pile in the middle, the zigzags, the ring round the crust): never on a half.
static func whole_only(r: Dictionary, id: String) -> bool:
	return str(placement(r, id).get("where", "")) in ["center", "pile", "zigzag", "ring"]

## The recipes known, regular and hidden apart ({regular, hidden}; the two known from the start count).
static func known_counts(r: Dictionary, farm: Dictionary) -> Dictionary:
	var out := {"regular": 0, "hidden": 0}
	for id in known_recipes(r, farm):
		if r.recipes[id].get("hidden") == true: out.hidden += 1
		else: out.regular += 1
	return out

## The shop looks the codex has earned (the rules' `looks`: one for so many regular recipes known, one for the hidden
## ones), in the rules' order; with `less` the counts taken off first (the recipes a shift found out: the looks before it).
static func looks_earned(r: Dictionary, farm: Dictionary, less := {}) -> Array:
	var have := known_counts(r, farm)
	for k in ["regular", "hidden"]: have[k] -= int(less.get(k, 0))
	return Array(r.get("looks", [])).filter(func(l):
		return (l.has("regular") and have.regular >= int(l.regular)) or (l.has("hidden") and have.hidden >= int(l.hidden))) \
		.map(func(l): return str(l.id))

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
## The submission `pizza_serve` takes (SEN-C-437 §4.4): grids (SEN-C-505: and each sauce's share of every cell), points,
## the bake (SEN-C-483: in, out and the turn record) and the moments, ms after the call;
## with the rules `r` slicing and boxing (SEN-C-440), the cuts, the box (every slice in, sealed or not) and when the
## pizza went into the box and was sealed (`cut`: {cuts, sliced, boxed, sealed}). The moments go in the server's order
## (topped, the bake, sliced, boxed, served): a later one is never put before an earlier one.
static func submission(work: Work, topped: int, bake: Dictionary, served: int, r := {}, cut := {}) -> Dictionary:
	var out := {"sauce": work.sauce_grid(), "sauce_share": work.sauce_shares(), "cheese": work.cheese_grid(),
		"toppings": work.points("top"), "season": work.points("season"), "after": work.points("after", false), "lines": work.strokes(),
		"bake": {"in_ms": int(bake.get("in_ms", topped)), "out_ms": int(bake.get("out_ms", topped)),
			"turns": Array(bake.get("turns", [])).map(func(p): return [int(p[0]), float(p[1])])}, "t": {"topped": topped}}
	var at := maxi(topped, int(out.bake.out_ms))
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

# ---------------------------------------------------------------- the brick oven (SEN-C-483)
## The order's oven (the server sends it with the order): {side, strength, width, ms, flares, shift?}. An order made before
## SEN-C-483 has none: the first band's oven with the fire on the left, no flares (only to show the bake: the server still
## counts that order's bakes).
static func oven_of(r: Dictionary, order: Dictionary) -> Dictionary:
	var o = order.get("oven")
	if o is Dictionary and o.has("ms"): return o
	var first: String = r.get("bands", ["novice"])[0] if not Array(r.get("bands", [])).is_empty() else "novice"
	var b: Dictionary = r.get("oven", {}).get("bands", {}).get(first, {})
	return {"side": 180, "strength": float(b.get("strength", 0.4)), "width": float(b.get("width", 0.15)),
		"ms": int(b.get("target_ms", 10000)), "flares": []}

## Where the fire is (degrees, the dough's way: anticlockwise from +x) `t` ms after the pizza went in: the oven's side,
## turned by its shift once it has come.
static func fire_side(oven: Dictionary, t: float) -> float:
	return Bake.side_at(oven, t)

## A flare under way `t` ms after the pizza went in.
static func flaring(oven: Dictionary, t: float) -> bool:
	return Bake.flare_at(oven, t)

## The turn record's angle at `t` (the server's: [0, 0] before the first point, straight between points, still after
## the last).
static func turn_at(turns: Array, t: float) -> float:
	var t0 := 0.0
	var a0 := 0.0
	for pt in turns:
		var t1 := float(pt[0])
		var a1 := float(pt[1])
		if t < t1: return a0 + (a1 - a0) * (t - t0) / (t1 - t0) if t1 > t0 else a1
		t0 = t1
		a0 = a1
	return a0

## The bake the server works out (bakeModel) from the oven's rules `ov`, the order's oven, the turn record and the time in
## the oven: {sectors, mean, spread, done, even, points, score}.
static func bake_model(ov: Dictionary, oven: Dictionary, turns: Array, dur: int) -> Dictionary:
	var b := Bake.new(ov, oven)
	b.run_to(dur, func(t: float) -> float: return turn_at(turns, t), true)
	return b.result()

## The look of a doneness for the dough's art (raw, baked, right, over, burnt) against the oven's width.
static func look_of(mean: float, width: float) -> String:
	if mean < OVEN_TARGET * 0.6: return "raw"
	if mean < OVEN_TARGET * (1.0 - width): return "baked"
	if mean <= OVEN_TARGET * (1.0 + width): return "right"
	return "over" if mean <= OVEN_TARGET * 1.25 else "burnt"

## The 8-sector model of the server's bakeModel, run step by step (the page runs it as the pizza bakes, with the live
## angle; bake_model runs it over the record, as the server does).
class Bake extends RefCounted:
	var ov: Dictionary
	var oven: Dictionary
	var sectors: Array[float] = []
	## How far it has run (ms after the pizza went in).
	var t := 0.0
	var _rate := 0.0
	func _init(oven_rules: Dictionary, the_oven: Dictionary) -> void:
		ov = oven_rules
		oven = the_oven
		for k in int(ov.get("sectors", 8)): sectors.append(0.0)
		_rate = OVEN_TARGET / (float(oven.get("ms", 10000)) * (1.0 + float(oven.get("strength", 0.0)) / PI))
	## Runs whole steps up to `to` (and the last part step with `finish`), the angle from `angle_at(mid-step)`.
	func run_to(to: float, angle_at: Callable, finish := false) -> void:
		var step := float(ov.get("step_ms", 50))
		var n := sectors.size()
		var s := float(oven.get("strength", 0.0))
		var mult := float(ov.get("flare_mult", 2.0))
		while t < to and (finish or t + step <= to):
			var dt := minf(step, to - t)
			var tm := t + dt / 2.0
			var phi: float = angle_at.call(tm)
			var side := side_at(oven, tm)
			var flare := flare_at(oven, tm)
			for k in n:
				var c := maxf(0.0, cos(deg_to_rad(360.0 * k / n + phi - side)))
				sectors[k] += _rate * (1.0 + s * c) * ((1.0 + (mult - 1.0) * c) if flare else 1.0) * dt
			t += dt
	static func side_at(o: Dictionary, at: float) -> float:
		var sh = o.get("shift")
		return float(o.get("side", 0)) + (float(sh[1]) if sh is Array and sh.size() == 2 and at >= float(sh[0]) else 0.0)
	static func flare_at(o: Dictionary, at: float) -> bool:
		for f in o.get("flares", []):
			if f is Array and f.size() == 2 and at >= float(f[0]) and at < float(f[0]) + float(f[1]): return true
		return false
	func mean() -> float:
		var sum := 0.0
		for d in sectors: sum += d
		return sum / sectors.size()
	func spread() -> float:
		var m := mean()
		return (sectors.max() - sectors.min()) / m if m > 0.0 else 1.0
	func result() -> Dictionary:
		var m := mean()
		var sp := spread()
		var width := float(oven.get("width", 0.15))
		var zero := float(ov.get("zero_off", 0.4))
		var off := absf(m - OVEN_TARGET) / OVEN_TARGET
		var done := 1.0 if off <= width else clampf(1.0 - (off - width) / (zero - width), 0.0, 1.0)
		var full := float(ov.get("even_full", 0.12))
		var even := 1.0 - clampf((sp - full) / (float(ov.get("even_zero", 0.5)) - full), 0.0, 1.0)
		var dp := int(ov.get("done_points", 12))
		var ep := int(ov.get("even_points", 8))
		var points := roundi(dp * done + ep * even)
		return {"sectors": sectors.duplicate(), "mean": m, "spread": sp, "done": done, "even": even, "points": points,
			"score": float(points) / maxi(1, dp + ep)}

## One bake on the peel (SEN-C-483 §2.1, §2.4): pushed in at `in_ms`, turned by the finger (following it, at most the
## oven's hand_dps), pulled out at `out_ms`. The turning goes into the record the server checks: a point every `spacing`
## ms while it turns (the tick before a turn starts too, so the straight line between points is the turn), at most
## max_points (past that every other point goes and the spacing doubles: the speed between points only drops).
class OvenRun extends RefCounted:
	var ov: Dictionary
	var oven: Dictionary
	var in_ms := -1
	var out_ms := -1
	## The pizza's angle (degrees, anticlockwise, from where it went in) and where the finger wants it.
	var turn := 0.0
	var target := 0.0
	var turns: Array = []
	var spacing := 100
	var bake: Bake
	var _t := 0
	var _tick := [0, 0.0]
	var _last := [0, 0.0]
	func _init(oven_rules: Dictionary, the_oven: Dictionary) -> void:
		ov = oven_rules
		oven = the_oven
		bake = Bake.new(ov, oven)
	func push(at: int) -> void:
		in_ms = at
	func baking() -> bool:
		return in_ms >= 0 and out_ms < 0
	## The ms since it went in (`now` the page's ms after the call).
	func since(now: int) -> int:
		return maxi(0, now - in_ms)
	## The finger turned the pizza by `deg` (it follows at the hand's speed).
	func steer(deg: float) -> void:
		if baking(): target += deg
	## The pizza turns towards the finger, the record ticks, the model bakes up to now. Within a frame the pizza turns
	## evenly from where it was to where it is now (C-483#54: a long frame's turning is spread over its ticks, as the
	## server reads the record, never put all on the first tick past it).
	func update(now: int) -> void:
		if not baking(): return
		var t := mini(since(now), int(ov.get("max_ms", 60000)))
		var most := float(ov.get("hand_dps", 180)) * (t - _t) / 1000.0
		var t0 := _t
		var a0 := turn
		turn += clampf(target - turn, -most, most)
		target = turn + clampf(target - turn, -90.0, 90.0)
		_t = t
		var a1 := turn
		var along := func(tm: float) -> float:
			return a0 if tm <= t0 or t <= t0 else (a1 if tm >= t else a0 + (a1 - a0) * (tm - t0) / (t - t0))
		while int(_tick[0]) + spacing <= t: _record(int(_tick[0]) + spacing, along.call(float(int(_tick[0]) + spacing)))
		bake.run_to(t, along)
	func _record(t: int, a: float) -> void:
		a = snappedf(a, 0.1)
		if a != float(_tick[1]):
			if _last != _tick: _add(_tick)
			_add([t, a])
		_tick = [t, a]
	func _add(pt: Array) -> void:
		if int(pt[0]) == 0 and float(pt[1]) == 0.0: return
		turns.append(pt.duplicate())
		_last = pt.duplicate()
		if turns.size() >= int(ov.get("max_points", 300)):
			var kept: Array = []
			for i in turns.size():
				if i % 2 == 1 or i == turns.size() - 1: kept.append(turns[i])
			turns = kept
			spacing *= 2
	## Out of the oven at `now`: the last turn recorded at that moment.
	func pull(now: int) -> void:
		if not baking(): return
		update(now)
		var t := mini(since(now), int(ov.get("max_ms", 60000)))
		if t > int(_tick[0]): _record(t, turn)
		out_ms = in_ms + t
	## The bake as `pizza_serve` takes it: {in_ms, out_ms, turns}.
	func record() -> Dictionary:
		return {"in_ms": in_ms, "out_ms": out_ms, "turns": turns.duplicate(true)}
