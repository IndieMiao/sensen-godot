extends RefCounted
## The North Beach Pizzeria's shift on the client (C-439; SEN-C-431): what the portrait page (pizza_shift.gd) needs of
## SEN-C-437's pizza commands, kept apart from the page so it can be checked headless.
##   - the rules' `pizza` section as the client reads it (Energy to open the shop for a shift of customers, order time,
##     bake time …; SEN-C-478);
##   - the order the server generated (`farm.pizza.order`), worded for the order card (copy: PM's C-45 final);
##   - Work (pizza_work.gd): the pizza being made on this device and the cells and points SEN-C-437 judges;
##   - the order's needs per half and the badges over the trays (done, under way, off the order), worked out here from
##     what is on the dough the way the server scores it, only to guide: the grade is the server's (C-435 §1.5);
##   - slicing and boxing (SEN-C-440): the guide lines for the order's slices, a swipe read as a cut, the cuts counted
##     as the server counts them;
##   - the submission `pizza_serve` takes and how a reply settles a served order (`farm.pizza.last`);
##   - SEN-C-483 (owner's SEN-Q-768, plan one): the brick oven's model (Bake, the server's bakeModel: 8 sectors, the fire
##     on one side of the order's own oven) and the turning on the peel recorded as the server takes it (OvenRun); the
##     customer's patience and mood, which only set the tip.
## The order and the reward are never worked out here: only the server generates and settles (SEN-C-437 §4).

const Work = preload("res://modules/dynamic_farm/pizza_work.gd")
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const HALVES := ["L", "R"]
const CELLS := Work.CELLS
## Coverage the server scores full (c ≥ 0.8). The badges call a half off the order when it has half the wrong sauce
## that zeroes it on the server (0.2), or a fifth of a sauce or cheese it wants none of (the server's 0.1–0.4 ramp:
## a stray brush edge is not called off).
const FULL_COVER := 0.8
const OFF_WRONG := 0.1
const OFF_NONE := 0.2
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
## A few / lots of: the topping in the plural.
const TOPPING_PLURALS := {"pepperoni": "pepperoni", "mushroom": "mushrooms", "corn": "corn", "pepper": "peppers", "onion": "onions",
	"pineapple": "pineapple", "olive": "olives", "tomato_slice": "tomato slices"}
const SEASONING_NAMES := {"chili": "Chili", "herbs": "Herbs"}
const SAUCE_NAMES := {"tomato": "Sauce", "cream": "Cream sauce"}
const PERSONALITY_TAGS := {"picky": "Picky", "generous": "Generous", "hurry": "In a hurry"}
const TIER_NAMES := {"perfect": "Perfect!", "great": "Great!", "okay": "Okay", "bad": "Not quite"}
const PART_NAMES := {"toppings": "Toppings", "sauce": "Sauce", "cheese": "Cheese", "bake": "Bake", "slices": "Slices", "box": "Box"}
## SEN-Q-768: the customer's mood at the hand-over (the server's MOODS), by the share of their patience used.
const MOODS := ["happy", "calm", "impatient", "angry"]
## The brick oven's target doneness (the server's OVEN_TARGET).
const OVEN_TARGET := 100.0
const LINES := {"title_split": "Half & Half", "title_whole": "Classic", "no_sauce": "No sauce", "cheese": "Cheese", "no_cheese": "No cheese",
	"sauce_only": "Sauce only", "plain": "Plain", "few": "A few %s", "lots": "Lots of %s", "join": " + ",
	"bakes": "%d bakes", "bake": "1 bake", "slices": "%d slices", "slice": "1 slice", "each_side": "%d on each side"}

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
	# SEN-C-483: the patience (only the tip) and the brick oven, as the server reads them.
	out.patience = p.get("patience", {}) if p.get("patience") is Dictionary else {}
	out.oven = p.get("oven", {}) if p.get("oven") is Dictionary else {}
	out.bands = Array(p.get("bands", [])).map(func(b): return str(b[0]) if b is Array and not b.is_empty() else "")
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
	var out := {"sauce": half.get("sauce"), "cheese": half.get("cheese") == true, "toppings": {}, "season": []}
	if half.get("toppings") is Dictionary: out.toppings = half.toppings.duplicate()
	if half.get("season") is Array: out.season = half.season.duplicate()
	var twist = order.get("twist")
	if twist is Dictionary and str(twist.get("half", "")) == h: out.toppings[str(twist.topping)] = str(twist.amount)
	return out

static func split(order: Dictionary) -> bool:
	return order.get("split") == true

static func title(order: Dictionary) -> String:
	return LINES.title_split if split(order) else LINES.title_whole

## One half worded for the order card: tomato sauce is the default and goes unsaid; `Sauce only`, `Plain`.
static func half_line(r: Dictionary, w: Dictionary) -> String:
	var parts: Array[String] = []
	var sauce = w.sauce
	var default_sauce: String = r.sauces[0] if not r.sauces.is_empty() else "tomato"
	if sauce == null: parts.append(LINES.no_sauce)
	elif str(sauce) != default_sauce: parts.append(SAUCE_NAMES.get(str(sauce), str(sauce).capitalize()))
	if w.cheese: parts.append(LINES.cheese)
	for id: String in r.toppings:
		if not w.toppings.has(id): continue
		var amount := str(w.toppings[id])
		var many: String = TOPPING_PLURALS.get(id, id.replace("_", " "))
		parts.append(LINES.few % many if amount == "few" else LINES.lots % many if amount == "lots" else TOPPING_NAMES.get(id, id.capitalize()))
	for id in w.season: parts.append(SEASONING_NAMES.get(str(id), str(id).capitalize()))
	if parts.is_empty(): return LINES.sauce_only if sauce != null else LINES.plain
	# Cheese goes unsaid only when nothing else is asked for (`Sauce only`); with toppings its absence is said.
	if not w.cheese and (not w.toppings.is_empty() or not w.season.is_empty()): parts.append(LINES.no_cheese)
	# Lower case after the first part (`Cheese + pepperoni`), as the C-435 order card writes it.
	for i in range(1, parts.size()): parts[i] = parts[i].substr(0, 1).to_lower() + parts[i].substr(1)
	return LINES.join.join(parts)

## The order card's rows: one per half ({half: "L"/"R", text}) or one for the whole pizza ({half: "", text}).
static func half_lines(r: Dictionary, order: Dictionary) -> Array:
	if not split(order): return [{"half": "", "text": half_line(r, want(order, "L"))}]
	return HALVES.map(func(h: String): return {"half": h, "text": half_line(r, want(order, h))})

## The slices the order wants (4, 6 or 8): the order card's chip and the cutting board's goal (SEN-C-440).
static func slices_wanted(order: Dictionary) -> int:
	return int(order.get("slices", 6))

static func slices_text(n: int) -> String:
	return LINES.slice if n == 1 else LINES.slices % n

## A half and half order's second goal line: as many on each side.
static func each_side_text(order: Dictionary) -> String:
	return LINES.each_side % (slices_wanted(order) / 2) if split(order) else ""

## The personality's tag on the order card (PM, C-431#19): Picky, Generous, In a hurry; none for the others.
static func personality_tag(order: Dictionary) -> String:
	return PERSONALITY_TAGS.get(str(order.get("personality", "")), "")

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

## The time that counts against the patience `elapsed` ms after the order's `at` (the server's patienceElapsed): from the
## shift's second customer on, less the rules' grace_ms (the result card, the last one leaving and the next walking in,
## SEN-C-483#12).
static func patience_elapsed(r: Dictionary, order: Dictionary, elapsed: int) -> int:
	var grace := int(r.get("patience", {}).get("grace_ms", 0)) if int(order.get("no", 1)) > 1 else 0
	return maxi(0, elapsed - grace)

## The customer's mood `elapsed` ms after reaching the counter (the server's moodOf): happy, calm, impatient, angry.
static func mood_of(r: Dictionary, order: Dictionary, elapsed: int) -> String:
	var t := patience_ms(r, order)
	if t <= 0: return ""
	var share := float(patience_elapsed(r, order, elapsed)) / t
	var lines: Array = r.get("patience", {}).get("moods", [0.5, 0.75, 1.0])
	for i in lines.size():
		if share <= float(lines[i]): return MOODS[i]
	return MOODS[MOODS.size() - 1]

## Every ingredient the order asks for, in tray order: sauces, cheese, toppings, seasonings: [{kind, id}].
static func needed(r: Dictionary, order: Dictionary) -> Array:
	var out: Array = []
	var ws := HALVES.map(func(h: String): return want(order, h))
	for s: String in r.sauces:
		if ws.any(func(w): return w.sauce != null and str(w.sauce) == s): out.append({"kind": "sauce", "id": s})
	if ws.any(func(w): return w.cheese): out.append({"kind": "cheese", "id": "mozzarella"})
	for t: String in r.toppings:
		if ws.any(func(w): return w.toppings.has(t)): out.append({"kind": "topping", "id": t})
	for s: String in r.seasonings:
		if ws.any(func(w): return w.season.has(s)): out.append({"kind": "season", "id": s})
	return out

## The trays on the prep bench: the default sauce always, every sauce, cheese, topping and seasoning the order asks for,
## and toppings it does not (up to `decoys`, from those the player's band has, chosen by the order's number) so the right
## ones have to be picked. The decoys stop at `limit` trays in all (C-435 §3.1: four to six); what the order asks for is
## never left out (SEN-C-449: a veteran's order can ask for up to 11); the bench slides when they do not fit.
static func trays(r: Dictionary, order: Dictionary, open_toppings: Array, decoys := 2, limit := 6) -> Array:
	var need := needed(r, order)
	var out: Array = []
	if not r.sauces.is_empty(): out.append({"kind": "sauce", "id": r.sauces[0]})
	for n: Dictionary in need:
		if not out.any(func(t): return t.kind == n.kind and t.id == n.id): out.append(n)
	if not out.any(func(t): return t.kind == "cheese"): out.insert(mini(out.size(), 1), {"kind": "cheese", "id": "mozzarella"})
	var spare: Array = open_toppings.filter(func(t): return not out.any(func(x): return x.kind == "topping" and x.id == t))
	var seed := int(order.get("id", 0))
	for i in decoys:
		if spare.is_empty() or out.size() >= limit: break
		out.append({"kind": "topping", "id": spare.pop_at(posmod(seed * 7 + i * 3, spare.size()))})
	return out

## The toppings a player at `served` customers has (SEN-C-437 bands; the server refuses others as `bad_topping`).
static func open_toppings(raw_rules: Dictionary, served: int) -> Array:
	var p = raw_rules.get("pizza", {})
	var bands: Array = p.get("bands", [])
	var at := 0
	for i in bands.size(): if served >= int(bands[i][1]): at = i
	var names := bands.slice(0, at + 1).map(func(b): return str(b[0]))
	var out: Array = []
	for id in p.get("ingredients", {}).get("toppings", {}):
		if names.has(str(p.ingredients.toppings[id])): out.append(str(id))
	return out

## The share of half `h` (its 18 cells) a grid has at `value` (0 counts any non-zero value as itself).
static func cover(grid: Array, h: String, value: int) -> float:
	var n := 0
	for i in CELLS:
		if Work.left_cell(i) != (h == "L"): continue
		if (value == 0 and int(grid[i]) != 0) or (value != 0 and int(grid[i]) == value): n += 1
	return n / 18.0

## How many of one topping (or pinches of a seasoning) count on half h.
static func count_on(pieces: Array, id: String, h: String) -> int:
	var n := 0
	for p: Dictionary in pieces:
		if p.id == id and Work.halves_at(float(p.x)).has(h): n += 1
	return n

# ---------------------------------------------------------------- the badges over the trays
## A badge per tray (C-435 §3.1): {kind, id, state, done, count, target, progress}. `state` is "" (nothing yet), "doing",
## "done" or "off" (too much, on a half that does not want it, or not on the order at all). count / target are for the
## toppings' and pinches' `2/3`; progress (0–1) is the sauce's and cheese's ring.
static func badges(r: Dictionary, order: Dictionary, work: Work, tray_list: Array) -> Array:
	var sauce_grid := work.sauce_grid()
	var cheese_grid := work.cheese_grid()
	var out: Array = []
	for t: Dictionary in tray_list:
		var b := {"kind": t.kind, "id": t.id, "state": "", "wanted": false, "count": 0, "target": 0, "progress": 0.0}
		match t.kind:
			"sauce": _sauce_badge(r, order, sauce_grid, b)
			"cheese": _cheese_badge(order, cheese_grid, b)
			_: _piece_badge(r, order, work.pieces, b)
		out.append(b)
	return out

static func _sauce_badge(r: Dictionary, order: Dictionary, grid: Array, b: Dictionary) -> void:
	var code := sauce_code(r, b.id)
	var wanting: Array = HALVES.filter(func(h: String): return want(order, h).sauce != null and str(want(order, h).sauce) == b.id)
	var off := false
	var progress := 0.0
	for h: String in HALVES:
		var mine := cover(grid, h, code)
		if wanting.has(h): progress += minf(1.0, mine / FULL_COVER) / wanting.size()
		elif mine >= (OFF_NONE if want(order, h).sauce == null else OFF_WRONG): off = true
	b.wanted = not wanting.is_empty()
	b.progress = progress
	b.state = "off" if off else "done" if b.wanted and progress >= 0.999 else "doing" if progress > 0.0 else ""

static func _cheese_badge(order: Dictionary, grid: Array, b: Dictionary) -> void:
	var wanting: Array = HALVES.filter(func(h: String): return want(order, h).cheese)
	var off := false
	var progress := 0.0
	for h: String in HALVES:
		var mine := cover(grid, h, 1)
		if wanting.has(h): progress += minf(1.0, mine / FULL_COVER) / wanting.size()
		elif mine >= OFF_NONE: off = true
	b.wanted = not wanting.is_empty()
	b.progress = progress
	b.state = "off" if off else "done" if b.wanted and progress >= 0.999 else "doing" if progress > 0.0 else ""

static func _piece_badge(r: Dictionary, order: Dictionary, pieces: Array, b: Dictionary) -> void:
	var off := false
	var done := true
	var any := false
	for h: String in HALVES:
		var w := want(order, h)
		var n := count_on(pieces, b.id, h)
		any = any or n > 0
		var amount = w.toppings.get(b.id) if b.kind != "season" else (season_amount(r, order) if w.season.has(b.id) else null)
		if amount != null:
			# An order from before takes one pinch of a seasoning or more (no amount: never too many).
			var span: Array = r.amounts.get(str(amount), [1, 1 << 20])
			b.target += int(span[0])
			b.count += n
			if n < int(span[0]): done = false
			if n > int(span[1]): off = true
		elif n > 0: off = true
	b.wanted = b.target > 0
	b.progress = clampf(float(b.count) / b.target, 0.0, 1.0) if b.wanted else 0.0
	b.state = "off" if off else "done" if b.wanted and done else "doing" if any else ""

## The amount each seasoning wanted is counted by (SEN-C-478, T-01: every pinch counts, as the toppings' pieces do); an
## order from before (it says its bakes) takes one pinch, as the server still scores it.
static func season_amount(r: Dictionary, order: Dictionary) -> String:
	return "" if order.has("bake") else str(r.get("season_amount", "few"))

## All the order's badges done and none off: the Bake peel is recommended (C-435 §1.3).
static func ready(badge_list: Array) -> bool:
	return not badge_list.any(func(b): return b.state == "off") \
		and badge_list.filter(func(b): return b.wanted).all(func(b): return b.state == "done")

## The halves the current tool is for (C-435 §3.2): those that want it and are not done yet; [] when both are (no
## highlight) or neither does.
static func halves_for(r: Dictionary, order: Dictionary, work: Work, kind: String, id: String) -> Array:
	if not split(order): return []
	var wanting: Array = []
	var undone: Array = []
	for h: String in HALVES:
		var w := want(order, h)
		var wants := false
		var done := false
		match kind:
			"sauce":
				wants = w.sauce != null and str(w.sauce) == id
				done = cover(work.sauce_grid(), h, sauce_code(r, id)) >= FULL_COVER
			"cheese":
				wants = w.cheese
				done = cover(work.cheese_grid(), h, 1) >= FULL_COVER
			"topping":
				wants = w.toppings.has(id)
				done = wants and count_on(work.pieces, id, h) >= int(r.amounts.get(str(w.toppings.get(id, "normal")), [1, 1])[0])
			"season":
				wants = w.season.has(id)
				done = wants and count_on(work.pieces, id, h) >= int(r.amounts.get(season_amount(r, order), [1, 1])[0])
		if wants: wanting.append(h)
		if wants and not done: undone.append(h)
	if wanting.size() == 2: return [] if undone.size() != 1 else undone
	return undone if not undone.is_empty() else wanting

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

## The guide lines for the order's slices (C-435 §5): evenly spaced, one along the halves' divide (90°), which a half and
## half order needs and the server's ideal for it keeps.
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
## The submission `pizza_serve` takes (SEN-C-437 §4.4): grids, points, the bake (SEN-C-483: in, out and the turn record)
## and the moments, ms after the call;
## with the rules `r` slicing and boxing (SEN-C-440), the cuts, the box (every slice in, sealed or not) and when the
## pizza went into the box and was sealed (`cut`: {cuts, sliced, boxed, sealed}). The moments go in the server's order
## (topped, the bake, sliced, boxed, served): a later one is never put before an earlier one.
static func submission(work: Work, topped: int, bake: Dictionary, served: int, r := {}, cut := {}) -> Dictionary:
	var out := {"sauce": work.sauce_grid(), "cheese": work.cheese_grid(), "toppings": work.points("top"), "season": work.points("season"),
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
