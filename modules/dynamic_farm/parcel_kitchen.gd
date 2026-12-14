extends RefCounted
## The cottage kitchen (C-224, 0.4.7): the client copy of server/src/parcels/kitchen.ts for the local store and the scene.
## Numbers: the owner's table (SEN-Q-342, SEN-C-223 §4), the interior (SEN-Q-343, SEN-C-220 D-552), three minigames chosen per
## dish (SEN-Q-350) and their design (SEN-Q-360, SEN-C-222 D-587); all in the rules' `kitchen`.
## - The cottage has a kitchen: 1 stove, 2 with the extension. Cooking costs no Energy, only time: the minigame, then the
##   tier's cook seconds (5 / 15 / 30).
## - `cook` {stove, recipe, pick?} takes the ingredients (a group's, like any common fish, is `pick`ed or else the cheapest there,
##   then the most in the bag) and saves the server-seeded plan on the pot. `cook_inputs` {stove, inputs} reports the
##   minigame's inputs once; `collect_dish` {stove} when ready replays them on the plan for the quality and puts the dish
##   in the bag: `dish_<recipe>`, `@good`, `@perfect` (P0's ids). `eat` {item}: not at full Energy; the tier and quality's
##   Energy, the same dish halved the second time that day (rounded up) and nothing from the third (P0's mealValue); at most
##   `meals.daily_cap` a player day (`cabinet_cap` with the warming cabinet), and at most `over_max` above Max Energy.
## - Dishes sell at Jasmine's for their recipe's price of that quality.
## - Kitchen upgrades (spice rack, warming cabinet, extension) count when the save's `kitchen.upgrades` has them: wider
##   minigame windows and the spice-rack dishes; the day's cap of 150; a second stove and the extension dishes.
## - SEN-C-225 (the owner's table §4.3, the rules' `upgrades`): `buy_kitchen_upgrade` {upgrade} at Scott's builds one at
##   once (nothing in the bag, nothing to place): a cottage, once each; the level, then the materials in the rules' order,
##   then the coins. The warming cabinet keeps dishes (C-220 design note §4, P0's way): a collected dish goes into the
##   cabinet while it has room (`cabinet` portions), else the bag; `eat` {item, from: "cabinet"} eats one from it and
##   `cabinet_take` {item} moves one into the bag (selling and requests take from the bag).
## - C-237: the request board's dish requests want a farm that cooks: collecting a dish counts it (`cooked`) and notes when
##   (`cooked_at`).
## The save's `kitchen` {pots, upgrades, cook_seq, meals, cabinet, cooked, cooked_at} is an optional field on v1: absent, an
## empty kitchen.
## SEN-C-777 (C-748 final §8): the recipes open by tier at the Cooking level `skills.cooking.tiers` gives (1 / 3 / 10: SKILL_LOW
## below), an upgrade's optional `cooking` level (the spice rack 3, the warming cabinet 6, the wing 10 at farm Lv8) after its farm
## level, and a recipe's optional `energy` (Beet Soup's 30) over its tier's.
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const UPGRADES := ["spice_rack", "warming_cabinet", "extension"]
const COMMANDS := ["cook", "cook_inputs", "collect_dish", "eat", "buy_kitchen_upgrade", "cabinet_take"]
## SEN-C-754: Cooking opens at farm Lv3 (R6); a dish out of the pot is Cooking experience (server kitchen.ts, skills.ts).
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const MAX_STOVES := 8
const MAX_INPUTS := 200
const QUALITY_SUFFIX := ["", "@good", "@perfect"]
const MAX_INT := 9007199254740991

static func empty_kitchen() -> Dictionary:
	return {"pots": [], "upgrades": {}, "cook_seq": 0, "meals": {"day": null, "energy": 0, "eaten": {}}, "cabinet": {}, "cooked": 0, "cooked_at": null}

# ------------------------------------------------------------------ rules (server kitchen.ts parseKitchenRules)

## The rules' `kitchen` with the server's bounds, whole numbers made ints; {} when out of them.
static func parse_rules(raw: Variant) -> Dictionary:
	if not raw is Dictionary: return {}
	var k: Dictionary = CookGames.ints(raw.duplicate(true))
	var st = k.get("stoves")
	if not st is Dictionary or not _count(st.get("base"), 1, MAX_STOVES) or not _count(st.get("extension"), int(st.base) if _count(st.get("base"), 1, MAX_STOVES) else 1, MAX_STOVES): return {}
	var m = k.get("meals")
	if not m is Dictionary or not _count(m.get("daily_cap"), 0, 10000) or not _count(m.get("cabinet_cap"), int(m.get("daily_cap", 0)) if _count(m.get("daily_cap"), 0, 10000) else 0, 10000) \
			or not _count(m.get("over_max"), 0, 10000): return {}
	if k.has("upgrades"):
		if not k.upgrades is Dictionary: return {}
		for u in k.upgrades:
			var rule = k.upgrades[u]
			if u not in UPGRADES or not rule is Dictionary or not _count(rule.get("coins"), 0, 1000000000) or not _count(rule.get("min_level"), 1, 1000) \
					or not rule.get("items") is Dictionary or rule.items.size() > 8 or (rule.has("cooking") and not _count(rule.cooking, 1, 99)):
				return {}
			for item in rule.items:
				if not _is_id(item) or not _count(rule.items[item], 1, 100000): return {}
	if k.has("cabinet") and not _count(k.cabinet, 0, 1000): return {}
	if not k.get("tiers") is Dictionary or k.tiers.is_empty(): return {}
	for tier in k.tiers:
		var t = k.tiers[tier]
		if not str(tier).is_valid_int() or str(tier).length() != 1 or str(tier) == "0" or not t is Dictionary or not _count(t.get("cook_seconds"), 0, 3600) \
				or not t.get("energy") is Array or t.energy.size() != 3 or not (t.energy as Array).all(func(e): return _count(e, 0, 10000)):
			return {}
	if not k.get("groups") is Dictionary: return {}
	for g in k.groups:
		var items = k.groups[g]
		if not _is_id(g) or not items is Array or items.is_empty() or items.size() > 32 or not (items as Array).all(_is_id): return {}
	if not k.get("styles") is Dictionary: return {}
	for style in k.styles:
		if not _is_id(style) or k.styles[style] not in CookGames.KINDS: return {}
	if not _games_fit(k): return {}
	if not k.get("recipes") is Dictionary or k.recipes.is_empty(): return {}
	for id in k.recipes:
		if not _recipe_fits(k, id, k.recipes[id]): return {}
	return k

static func _games_fit(k: Dictionary) -> bool:
	var g = k.get("games")
	if not g is Dictionary: return false
	var tiers: Array = k.tiers.keys()
	var pct := func(x: Dictionary) -> bool: return _count(x.get("perfect_pct"), 1, 100) and _count(x.get("good_pct"), 0, int(x.perfect_pct))
	var o = g.get("order")
	if not o is Dictionary or not _count(o.get("max_inputs"), 1, MAX_INPUTS) or not _count(o.get("lead_ms"), 0, 60000) \
			or not _count(o.get("tail_ms"), 0, 60000) or not _count(o.get("cue_jitter_ms"), 0, 5000) or not _count(o.get("perfect_ms"), 0, 5000) \
			or not _count(o.get("good_ms"), int(o.perfect_ms), 5000) or not pct.call(o) or not o.get("decoys") is Array \
			or not (o.decoys as Array).all(_is_id) or not o.get("rack") is Dictionary or not _count(o.rack.get("perfect_ms"), 0, 5000) \
			or not _count(o.rack.get("good_ms"), 0, 5000) or not o.get("tiers") is Dictionary:
		return false
	for t in tiers:
		var ot = o.tiers.get(t)
		if not ot is Dictionary or not _count(ot.get("gap_ms"), 2 * int(o.cue_jitter_ms) + 1, 60000) \
				or (ot.has("perfect_ms") and not _count(ot.perfect_ms, 0, 5000)) or (ot.has("good_ms") and not _count(ot.good_ms, 0, 5000)):
			return false
	var h = g.get("heat")
	if not h is Dictionary or not _count(h.get("max_inputs"), 1, MAX_INPUTS) or not _count(h.get("tick_ms"), 10, 1000) \
			or not _count(h.get("start_temp"), 0, 1000) or not _count(h.get("approach_pct"), 1, 100) or not h.get("targets") is Array \
			or h.targets.size() != 4 or not (h.targets as Array).all(func(x): return _count(x, 0, 1000)) or not _count(h.get("stage_jitter"), 0, 100) \
			or not _count(h.get("stage_step_ms"), 0, 10000) or not _count(h.get("band_jitter"), 0, 100) or not _count(h.get("band_step"), 0, 1000) \
			or not _count(h.get("grace_ticks"), 0, 1000) or not _count(h.get("flare_temp"), 0, 1000) or not _count(h.get("splash_temp"), -1000, 0) \
			or not pct.call(h) or not h.get("rack") is Dictionary or not _count(h.rack.get("band_width"), 0, 1000) \
			or not h.get("stages") is Dictionary or h.stages.is_empty() or not h.get("tiers") is Dictionary:
		return false
	for n in h.stages:
		var s = h.stages[n]
		if not _is_id(n) or not s is Dictionary or not _count(s.get("ms"), int(h.stage_jitter) * int(h.stage_step_ms) + int(h.tick_ms), 60000) \
				or not _count(s.get("mid"), 0, 1000):
			return false
	for t in tiers:
		var ht = h.tiers.get(t)
		if not ht is Dictionary or not _count(ht.get("band_width"), 1, 1000) or not _count(ht.get("flares"), 0, 8): return false
	var c = g.get("chop")
	if not c is Dictionary or not _count(c.get("max_inputs"), 1, MAX_INPUTS) or not _count(c.get("count_in_beats"), 0, 16) \
			or not _count(c.get("tail_ms"), 0, 10000) or not _count(c.get("bar_slots"), 1, 32) or not _count(c.get("perfect_ms"), 0, 1000) \
			or not _count(c.get("good_ms"), int(c.perfect_ms), 1000) or not pct.call(c) or not c.get("rack") is Dictionary \
			or not _count(c.rack.get("perfect_ms"), 0, 1000) or not _count(c.rack.get("good_ms"), 0, 1000) or not c.get("patterns") is Array \
			or c.patterns.is_empty() or not c.get("tiers") is Dictionary:
		return false
	for p in c.patterns:
		if not p is Array or p.size() != int(c.bar_slots) or not (p as Array).all(func(x): return x is int and (x == 0 or x == 1)): return false
	for t in tiers:
		var ct = c.tiers.get(t)
		if not ct is Dictionary or not _count(ct.get("eighth_ms"), 50, 2000) or not ct.get("notes") is Array or ct.notes.size() != 2 \
				or not _count(ct.notes[0], 1, int(c.bar_slots)) or not _count(ct.notes[1], int(ct.notes[0]), int(c.bar_slots)):
			return false
		var fits := false
		for p in c.patterns:
			var n := 0
			for x in p: n += int(x)
			if n >= int(ct.notes[0]) and n <= int(ct.notes[1]): fits = true
		if not fits: return false
	return true

static func _recipe_fits(k: Dictionary, id: Variant, rec: Variant) -> bool:
	if not _is_id(id) or not rec is Dictionary or not k.tiers.has(str(rec.get("tier"))) or not _is_id(rec.get("style")) \
			or not rec.get("items") is Dictionary or rec.items.is_empty() or not rec.get("sell") is Array or rec.sell.size() != 3 \
			or not (rec.sell as Array).all(func(p): return _count(p, 1, 100000)) \
			or (rec.has("energy") and (not rec.energy is Array or rec.energy.size() != 3 or not (rec.energy as Array).all(func(e): return _count(e, 0, 10000)))):
		return false
	for item in rec.items:
		if not _count(rec.items[item], 1, 99): return false
		if str(item).begins_with("@"):
			if not k.groups.has(str(item).substr(1)): return false
		elif not _is_id(item): return false
	if rec.has("unlock") and rec.unlock not in UPGRADES: return false
	var kind := game_of(k, rec)
	if kind == "": return false
	var ref := func(x) -> bool: return x is String and (rec.items.has(x) if str(x).begins_with("@") else _is_id(x))
	match kind:
		"order":
			var steps = rec.get("steps")
			if not steps is Array or steps.is_empty() or steps.size() > 8 or not (steps as Array).all(ref): return false
			var seen := {}
			for s in steps: seen[s] = true
			if seen.size() != steps.size(): return false
		"heat":
			var stages = rec.get("stages")
			if not stages is Array or stages.is_empty() or stages.size() > 6 \
					or not (stages as Array).all(func(s): return s is String and k.games.heat.stages.has(s)):
				return false
		"chop":
			var bars = rec.get("bars")
			if not bars is Array or bars.is_empty() or bars.size() > 12 \
					or not (bars as Array).all(func(b): return ref.call(b) and (str(b).begins_with("@") or rec.items.has(b))):
				return false
	return true

## Which minigame a recipe plays: its `game`, else its style's; "" when neither.
static func game_of(k: Dictionary, rec: Dictionary) -> String:
	if rec.has("game"): return str(rec.game) if rec.game in CookGames.KINDS else ""
	return str(k.styles.get(rec.get("style", ""), ""))

# ------------------------------------------------------------------ save (server kitchenOf)

## The save's kitchen; absent (older saves) or malformed parts read empty, malformed pots dropped. A copy, numbers made ints.
static func kitchen_of(raw: Variant) -> Dictionary:
	var k := empty_kitchen()
	if not raw is Dictionary: return k
	if raw.get("pots") is Array:
		for p in raw.pots:
			if not p is Dictionary or not _count(p.get("stove"), 1, MAX_STOVES) or not _is_id(p.get("recipe")) or not p.get("items") is Dictionary \
					or not _number(p.get("started_at")) or not _number(p.get("ready_at")) or not p.get("game") is Dictionary \
					or p.game.get("kind") not in CookGames.KINDS or not (p.get("inputs") == null or p.get("inputs") is Array):
				continue
			if (k.pots as Array).any(func(x): return int(x.stove) == int(p.stove)): continue
			k.pots.append(CookGames.ints(p.duplicate(true)))
	if raw.get("upgrades") is Dictionary:
		for u in raw.upgrades:
			if u in UPGRADES and _number(raw.upgrades[u]): k.upgrades[u] = int(raw.upgrades[u])
	if _count(raw.get("cook_seq"), 0, 2147483647): k.cook_seq = int(raw.cook_seq)
	if _count(raw.get("cooked"), 0, 2147483647): k.cooked = int(raw.cooked)
	if _number(raw.get("cooked_at")): k.cooked_at = int(raw.cooked_at)
	var m = raw.get("meals")
	if m is Dictionary and m.get("day") is String and RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}$").search(m.day) != null:
		k.meals.day = m.day
		if _count(m.get("energy"), 0, 1000000): k.meals.energy = int(m.energy)
		if m.get("eaten") is Dictionary:
			for r in m.eaten:
				if _is_id(r) and _count(m.eaten[r], 1, 1000000): k.meals.eaten[r] = int(m.eaten[r])
	if raw.get("cabinet") is Dictionary:
		for item in raw.cabinet:
			if item is String and not parse_dish(item).is_empty() and _count(raw.cabinet[item], 1, 1000000): k.cabinet[item] = int(raw.cabinet[item])
	return k

# ------------------------------------------------------------------ facts (server kitchen.ts)

static func dish_id(recipe: String, quality: int) -> String:
	return "dish_%s%s" % [recipe, QUALITY_SUFFIX[clampi(quality, 0, 2)]]

## An item id split into recipe and quality, or {} when it is not a dish.
static func parse_dish(id: String) -> Dictionary:
	var m := RegEx.create_from_string("^dish_([a-z0-9_-]{1,64}?)(?:@(good|perfect))?$").search(id)
	if m == null: return {}
	var q := m.get_string(2)
	return {"recipe": m.get_string(1), "quality": 2 if q == "perfect" else (1 if q == "good" else 0)}

static func kitchen(state: Dictionary) -> Dictionary:
	return state.kitchen if state.get("kitchen") is Dictionary else empty_kitchen()

static func has_upgrade(state: Dictionary, upgrade: String) -> bool:
	return kitchen(state).get("upgrades", {}).has(upgrade)

static func stove_count(k: Dictionary, state: Dictionary) -> int:
	return int(k.stoves.extension) if has_upgrade(state, "extension") else int(k.stoves.base)

static func meal_cap(k: Dictionary, state: Dictionary) -> int:
	return int(k.meals.cabinet_cap) if has_upgrade(state, "warming_cabinet") else int(k.meals.daily_cap)

static func unlocked(state: Dictionary, rec: Dictionary) -> bool:
	return not rec.has("unlock") or has_upgrade(state, str(rec.unlock))

## How many dishes the warming cabinet keeps: the rules' `cabinet` once it is built, else 0.
static func cabinet_cap(k: Dictionary, state: Dictionary) -> int:
	return int(k.get("cabinet", 0)) if has_upgrade(state, "warming_cabinet") else 0

## The dishes in the warming cabinet now.
static func cabinet_count(state: Dictionary) -> int:
	var n := 0
	for item in kitchen(state).get("cabinet", {}): n += int(kitchen(state).cabinet[item])
	return n

## Why `upgrade` cannot be bought now (server kitchen.ts upgradeRefusal, the same order), {} when it can: UNKNOWN_UPGRADE,
## ALREADY_BUILT, NO_HOUSE, CONDITION_NOT_MET {level, min_level}, SEN-C-777 SKILL_LOW {skill, level, need} (Cooking, from `rules`),
## NOT_ENOUGH {item, have, need} in the rules' order, NOT_ENOUGH_COINS {coins, need}.
static func upgrade_refusal(k: Dictionary, state: Dictionary, upgrade: String, has_home: bool, rules: Dictionary = {}) -> Dictionary:
	var rule: Dictionary = k.get("upgrades", {}).get(upgrade, {}) if upgrade in UPGRADES else {}
	if rule.is_empty(): return {"code": "UNKNOWN_UPGRADE", "detail": {"upgrade": upgrade}}
	if has_upgrade(state, upgrade): return {"code": "ALREADY_BUILT", "detail": {"upgrade": upgrade}}
	if not has_home: return {"code": "NO_HOUSE", "detail": {}}
	var level := int(state.get("level", 1))
	if level < int(rule.min_level): return {"code": "CONDITION_NOT_MET", "detail": {"level": level, "min_level": int(rule.min_level)}}
	if rule.has("cooking"):
		var cooking := Skills.level(rules, state, "cooking")
		if cooking < int(rule.cooking): return {"code": "SKILL_LOW", "detail": {"skill": "cooking", "level": cooking, "need": int(rule.cooking)}}
	var bag: Dictionary = state.get("bag", {})
	for item: String in rule.items:
		if int(bag.get(item, 0)) < int(rule.items[item]):
			return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": int(bag.get(item, 0)), "need": int(rule.items[item])}}
	if int(state.get("coins", 0)) < int(rule.coins): return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(state.get("coins", 0)), "need": int(rule.coins)}}
	return {}

## The pot on stove `stove`, or {}.
static func pot_on(state: Dictionary, stove: int) -> Dictionary:
	for p: Dictionary in kitchen(state).pots:
		if int(p.stove) == stove: return p
	return {}

## The day's meals; a new player day starts empty (written in place on state.kitchen). `day_key` is the player day now.
static func meals_today(state: Dictionary, day_key: String) -> Dictionary:
	var k: Dictionary = state.kitchen
	if k.meals.get("day") != day_key: k.meals = {"day": day_key, "energy": 0, "eaten": {}}
	return k.meals

## What eating `item` would give now before the day's cap: the tier and quality's Energy, the second of the day half
## (rounded up), from the third 0 (P0 mealValue).
static func meal_value(k: Dictionary, state: Dictionary, item: String, day_key: String) -> int:
	var dish := parse_dish(item)
	if dish.is_empty() or not k.get("recipes", {}).has(dish.recipe): return 0
	var rec: Dictionary = k.recipes[dish.recipe]
	var full := int((rec.energy if rec.has("energy") else k.tiers[str(rec.tier)].energy)[dish.quality])
	var meals: Dictionary = kitchen(state).meals
	var eaten := int(meals.eaten.get(dish.recipe, 0)) if meals.get("day") == day_key else 0
	return full if eaten == 0 else (ceili(full / 2.0) if eaten == 1 else 0)

## SEN-C-777: the Cooking level a dish of `tier` needs (skills.cooking.tiers; 1 without skills or a tier there).
static func tier_level(rules: Dictionary, tier: int) -> int:
	return int(rules.get("skills", {}).get("cooking", {}).get("tiers", {}).get(str(tier), 1))

## SEN-C-777: why the Cooking level holds `rec` back ({code: SKILL_LOW, detail}), {} when it does not.
static func skill_refusal(rules: Dictionary, state: Dictionary, rec: Dictionary) -> Dictionary:
	var need := tier_level(rules, int(rec.tier))
	var cooking := Skills.level(rules, state, "cooking")
	return {"code": "SKILL_LOW", "detail": {"skill": "cooking", "level": cooking, "need": need}} if cooking < need else {}

## Energy eaten today against the cap (0 on a new day).
static func eaten_today(state: Dictionary, day_key: String) -> int:
	var meals: Dictionary = kitchen(state).meals
	return int(meals.get("energy", 0)) if meals.get("day") == day_key else 0

## An item's price at Jasmine's: the rules' sell price, a dish its recipe's price of its quality; -1 when not sold.
## SEN-C-830 (R20 the gold bell collar, server sellPrice): given the seller's `bag`, a price-raising tool in it (`processing.sell_bonus`)
## adds its percent to its goods, rounded to whole coins; without `bag` the plain price (a request's floor and the like).
static func sell_price(rules: Dictionary, item: String, bag = null) -> int:
	var prices: Dictionary = rules.get("economy", {}).get("sell_prices", {})
	if prices.has(item):
		var percent := sell_bonus_percent(rules, item, bag) if bag is Dictionary else 0
		return roundi(float(prices[item]) * (100 + percent) / 100.0) if percent > 0 else int(prices[item])
	var dish := parse_dish(item)
	var recipes: Dictionary = rules.get("kitchen", {}).get("recipes", {})
	if dish.is_empty() or not recipes.has(dish.recipe): return -1
	return int(recipes[dish.recipe].sell[dish.quality])

## SEN-C-830 (server sellBonusPercent): the percent the price-raising tools in `bag` add to `item` (`processing.sell_bonus`), 0 none.
static func sell_bonus_percent(rules: Dictionary, item: String, bag: Dictionary) -> int:
	var percent := 0
	for b: Dictionary in rules.get("processing", {}).get("sell_bonus", []):
		if int(bag.get(b.item, 0)) > 0 and item in b.goods: percent += int(b.percent)
	return percent

## The ingredients a recipe takes from the bag: {take: {item: n}, chosen: {@group: item}}, or {code, detail} (server
## ingredientsFor): named ones as they are; a group's the `pick` (BAD_PICK when not in it), else the cheapest with enough,
## then the most in the bag, then the group's order. NOT_ENOUGH {item, have, need} (a group's item is @group).
static func ingredients_for(rules: Dictionary, state: Dictionary, rec: Dictionary, pick: Dictionary = {}) -> Dictionary:
	var k: Dictionary = rules.kitchen
	var prices: Dictionary = rules.get("economy", {}).get("sell_prices", {})
	var bag: Dictionary = state.get("bag", {})
	var take := {}
	var chosen := {}
	var left := func(item: String) -> int: return int(bag.get(item, 0)) - int(take.get(item, 0))
	for key: String in rec.items:
		var need := int(rec.items[key])
		var item := key
		if key.begins_with("@"):
			var members: Array = k.groups[key.substr(1)]
			if pick.has(key):
				if not members.has(pick[key]): return {"code": "BAD_PICK", "detail": {"group": key, "item": pick[key]}}
				item = str(pick[key])
			else:
				var ok: Array = members.filter(func(x): return left.call(x) >= need)
				if ok.is_empty():
					var most := 0
					for x in members: most = maxi(most, left.call(x))
					return {"code": "NOT_ENOUGH", "detail": {"item": key, "have": most, "need": need}}
				ok.sort_custom(func(a, b) -> bool:
					var pa := int(prices.get(a, MAX_INT))
					var pb := int(prices.get(b, MAX_INT))
					if pa != pb: return pa < pb
					if left.call(a) != left.call(b): return left.call(a) > left.call(b)
					return members.find(a) < members.find(b))
				item = ok[0]
			chosen[key] = item
		if left.call(item) < need: return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": maxi(0, left.call(item)), "need": need}}
		take[item] = int(take.get(item, 0)) + need
	return {"take": take, "chosen": chosen}

## Why a command of this shape is refused before it runs (server parseKitchenCommand), or "".
static func shape_refusal(c: Dictionary) -> String:
	match str(c.get("type", "")):
		"cook":
			if not _count(c.get("stove"), 1, MAX_STOVES) or not _is_id(c.get("recipe")): return "SCHEMA"
			if c.has("pick"):
				if not c.pick is Dictionary or c.pick.size() > 8: return "SCHEMA"
				for g in c.pick:
					if not g is String or not g.begins_with("@") or not _is_id(g.substr(1)) or not _is_id(c.pick[g]): return "SCHEMA"
		"cook_inputs":
			if not _count(c.get("stove"), 1, MAX_STOVES) or not c.get("inputs") is Array or c.inputs.size() > MAX_INPUTS: return "SCHEMA"
		"collect_dish":
			if not _count(c.get("stove"), 1, MAX_STOVES): return "SCHEMA"
		"eat":
			if not c.get("item") is String or str(c.item).length() > 80: return "SCHEMA"
			if c.has("from") and c.from not in ["bag", "cabinet"]: return "SCHEMA"
		"buy_kitchen_upgrade":
			if not c.get("upgrade") is String or str(c.upgrade).length() > 64: return "SCHEMA"
		"cabinet_take":
			if not c.get("item") is String or str(c.item).length() > 80: return "SCHEMA"
	return ""

## One kitchen command on `next` (apply's copy, Energy settled to now), changed only on success: {code, detail}, code ""
## when done. `top` is Max Energy, `day` the player day now.
static func apply_command(rules: Dictionary, next: Dictionary, c: Dictionary, now: int, has_home: bool, top: int, day: String) -> Dictionary:
	var k: Dictionary = rules.get("kitchen", {})
	if k.is_empty(): return {"code": "NO_KITCHEN", "detail": {}}
	next.kitchen = kitchen_of(next.get("kitchen"))
	match str(c.type):
		"cook":
			if not has_home: return {"code": "NO_HOUSE", "detail": {}}
			var locked := Skills.open_refusal(rules, next, "cooking")
			if not locked.code.is_empty(): return locked
			var recipe := str(c.recipe)
			if not k.recipes.has(recipe): return {"code": "UNKNOWN_RECIPE", "detail": {"recipe": recipe}}
			var rec: Dictionary = k.recipes[recipe]
			# SEN-C-777: a tier opens at its Cooking level.
			var low := skill_refusal(rules, next, rec)
			if not low.is_empty(): return low
			if not unlocked(next, rec): return {"code": "LOCKED", "detail": {"upgrade": rec.unlock}}
			var stoves := stove_count(k, next)
			var stove := int(c.stove)
			if stove > stoves: return {"code": "NO_STOVE", "detail": {"stove": stove, "stoves": stoves}}
			var busy := pot_on(next, stove)
			if not busy.is_empty(): return {"code": "STOVE_BUSY", "detail": {"stove": stove, "ready_at": int(busy.ready_at)}}
			var got := ingredients_for(rules, next, rec, c.get("pick", {}))
			if got.has("code"): return got
			for item: String in got.take:
				next.bag[item] = int(next.bag[item]) - int(got.take[item])
				if int(next.bag[item]) <= 0: next.bag.erase(item)
			next.kitchen.cook_seq = int(next.kitchen.cook_seq) + 1
			var seed := hash32("cook:%d:%d" % [now, int(next.kitchen.cook_seq)])
			var put := func(x): return got.chosen.get(x, x)
			var content := {"tier": int(rec.tier), "rack": has_upgrade(next, "spice_rack")}
			if rec.has("steps"): content.steps = (rec.steps as Array).map(put)
			if rec.has("stages"): content.stages = (rec.stages as Array).duplicate()
			if rec.has("bars"): content.bars = (rec.bars as Array).map(put)
			var game := CookGames.plan_game(k.games, game_of(k, rec), content, seed)
			next.kitchen.pots.append({"stove": stove, "recipe": recipe, "items": got.take, "started_at": now,
				"ready_at": now + int(game.duration_ms) + int(k.tiers[str(rec.tier)].cook_seconds) * 1000, "game": game, "inputs": null})
			next.kitchen.pots.sort_custom(func(a, b): return int(a.stove) < int(b.stove))
		"cook_inputs":
			var p := pot_on(next, int(c.stove))
			if p.is_empty(): return {"code": "NO_POT", "detail": {"stove": int(c.stove)}}
			if p.inputs != null: return {"code": "INPUTS_SENT", "detail": {"stove": int(c.stove)}}
			# Never later than the pot has been on the stove (server kitchen.ts): a whole round of cue-exact inputs sent
			# right after cooking is not taken.
			var played := now - int(p.started_at)
			var kept: Array = (c.inputs as Array).filter(func(v): return CookGames.input_shape(str(p.game.kind), v) \
				and int(v[0] if v is Array else v) <= played).slice(0, int(p.game.max_inputs))
			p.inputs = CookGames.ints(kept)
		"collect_dish":
			var p := pot_on(next, int(c.stove))
			if p.is_empty(): return {"code": "NO_POT", "detail": {"stove": int(c.stove)}}
			if now < int(p.ready_at): return {"code": "NOT_READY", "detail": {"ready_at": int(p.ready_at)}}
			var dish := dish_id(str(p.recipe), int(result_of(p).tier))
			# SEN-C-225: into the warming cabinet while it has room, else the bag.
			var into: Dictionary = next.kitchen.cabinet if cabinet_count(next) < cabinet_cap(k, next) else next.bag
			into[dish] = int(into.get(dish, 0)) + 1
			next.kitchen.pots = (next.kitchen.pots as Array).filter(func(x): return int(x.stove) != int(c.stove))
			next.kitchen.cooked = int(next.kitchen.cooked) + 1
			next.kitchen.cooked_at = now
			Skills.on_dish(rules, next, str(p.recipe), int(k.recipes.get(str(p.recipe), {}).get("tier", 1)), day)
		"eat":
			var item := str(c.item)
			var dish := parse_dish(item)
			if dish.is_empty() or not k.recipes.has(dish.recipe): return {"code": "NOT_EDIBLE", "detail": {"item": item}}
			# SEN-C-225: from: "cabinet" eats the warming cabinet's.
			var cabinet := str(c.get("from", "")) == "cabinet"
			var source: Dictionary = next.kitchen.cabinet if cabinet else next.bag
			if int(source.get(item, 0)) <= 0:
				var short := {"item": item, "have": 0, "need": 1}
				if cabinet: short.from = "cabinet"
				return {"code": "NOT_ENOUGH", "detail": short}
			var e: Dictionary = next.energy
			if int(e.value) >= top: return {"code": "ENERGY_FULL", "detail": {}}
			var value := meal_value(k, next, item, day)
			var meals := meals_today(next, day)
			var counted := maxi(0, mini(value, meal_cap(k, next) - int(meals.energy)))
			var gain := maxi(0, mini(counted, top + int(k.meals.over_max) - int(e.value)))
			source[item] = int(source[item]) - 1
			if int(source[item]) <= 0: source.erase(item)
			meals.eaten[dish.recipe] = int(meals.eaten.get(dish.recipe, 0)) + 1
			meals.energy = int(meals.energy) + counted
			e.value = int(e.value) + gain
			if int(e.value) >= top: e.at = now
		"buy_kitchen_upgrade":
			# At Scott's (the town keeps the sheet there): the server checks the conditions, takes the materials and coins.
			var upgrade := str(c.upgrade)
			var refusal := upgrade_refusal(k, next, upgrade, has_home, rules)
			if not refusal.is_empty(): return refusal
			var rule: Dictionary = k.upgrades[upgrade]
			for item: String in rule.items:
				next.bag[item] = int(next.bag[item]) - int(rule.items[item])
				if int(next.bag[item]) <= 0: next.bag.erase(item)
			next.coins = int(next.get("coins", 0)) - int(rule.coins)
			next.kitchen.upgrades[upgrade] = now
		"cabinet_take":
			var item := str(c.item)
			if int(next.kitchen.cabinet.get(item, 0)) <= 0:
				return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": 0, "need": 1, "from": "cabinet"}}
			next.kitchen.cabinet[item] = int(next.kitchen.cabinet[item]) - 1
			if int(next.kitchen.cabinet[item]) <= 0: next.kitchen.cabinet.erase(item)
			next.bag[item] = int(next.bag.get(item, 0)) + 1
	return {"code": "", "detail": {}}

## A pot's result: its saved plan judged on its reported inputs (none: no inputs).
static func result_of(pot: Dictionary) -> Dictionary:
	return CookGames.judge(pot.game, pot.inputs if pot.get("inputs") is Array else [])

## 32-bit FNV-1a with murmur3's finish, the server's hash32 (parcel_farm.gd's, here so the kitchen does not load the farm).
static func hash32(key: String) -> int:
	var h := 0x811c9dc5
	for ch in key.to_ascii_buffer(): h = ((h ^ ch) * 0x01000193) & 0xFFFFFFFF
	h ^= h >> 16
	h = _mul32(h, 0x85ebca6b)
	h ^= h >> 13
	h = _mul32(h, 0xc2b2ae35)
	h ^= h >> 16
	return h

static func _mul32(a: int, b: int) -> int:
	return (a * (b & 0xFFFF) + (((a * (b >> 16)) & 0xFFFF) << 16)) & 0xFFFFFFFF

static func _is_id(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(value) != null

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _count(value: Variant, low: int, high: int) -> bool:
	return _number(value) and float(value) == floorf(float(value)) and float(value) >= low and float(value) <= high
