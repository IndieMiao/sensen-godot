extends RefCounted
## SEN-C-777 (the dynamic farm's batch 4, final plan SEN-C-748 attachment-8902 §8 R18–R22 and §11 R37, owner SEN-Q-1201): processing,
## the workbench and the farm's upkeep while away, the client copy of server/src/parcels/processing.ts for the local store and the
## scene. Numbers are the rules' `processing`.
## - The processing buildings (`processing.buildings`: seven and the workbench) each keep a queue on the building itself (`jobs`, it
##   goes with the plot). `process` {building, recipe, count} takes each item's inputs and queues them after the queue's end, one after
##   another, `seconds` each: every item's finishing time is fixed when it is queued, so it is made while the player is away (R37) and
##   nothing settles. A recipe wants its building's skill (Cooking, or Crafting for the loom and the workbench) open and at its level.
## - The queue (R22): what a building has queued ends at most `queue_hours` (10) from now; with the queue upgrade (`upgrades.queue`,
##   bought once at Scott's, `buy_farm_upgrade`) 16, for every processing building. The save's `farm_upgrades` goes with the person.
## - `collect_goods` {building} takes the items done into the bag in the queue's order, each giving the building's skill `xp.base` (2)
##   and 1 more each `xp.per_seconds` (1,800 s) of machine time (R5) at the recipe's level (R3); the first of a recipe 10 more (R2,
##   `make:<recipe>`). The rest stay queued. Demolished (save_layout, SEN-Q-1254 A): its goods done collected, the item in hand lost,
##   the inputs of the rest back (demolish_jobs).
## - The workbench (R20): `craft` {building, craft, count} makes `crafts` at once at the `crafts_at` building: the farm at `min_level`,
##   Crafting at `crafting`, the items taken, `xp` Crafting each (the first 10 more, `craft:<id>`). One with `nth` is the n-th of its
##   item (tools 1, fish traps 1–3): made one at a time and only once (and pays once). SEN-C-830 (V-2898 point 2): made or not is
##   the first-make record (`craft:<id>` in skills.firsts), not the bag's count, so a tool that later leaves the bag stays made; the
##   n-th wants the (n − 1)-th made first. Before C-830 a save's bag holding them counts as made too (crafted).
## - The tools' effects (R20, SEN-C-830): sickles, the seed bag and the sprinkler work `tools` cells a press; the big can's and the
##   sprinkler's pail and the pump's water are the farm's `watering`; the feed bucket is `feeding` (feed_energy); the gold bell
##   collar is `sell_bonus` (Kitchen.sell_price with the bag); the pearl rod is the fishing rules' `coin_bonus` (SEN-C-846,
##   ParcelFishing.cast_coins).
## - The auto feeder (R37, `upgrades.feeder`): a trough with `trough_hours` holds its `hours` (16) once bought.
## - The pier's fish traps (R20, R37; `traps`): as many slots as fish traps in the bag. `set_trap` {trap} takes a pea bait and fixes
##   its `fish` fish at once (each picked evenly from the fish the Fishing level reaches that need no rod or bait, by the server's
##   random source; here, the local stand-in's and the shared cases', by hash32 of parcel, slot, time and which); `collect_trap`
##   {trap} after `seconds` (8 h) puts them in the bag, each `xp` Fishing at the highest of those fish's levels. The save's `traps`
##   (with the person): {set_at, fish} or null a slot.
## Shared cases: tests/dynamic_farm/fixtures/processing_cases.json.
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
## hash32 (the server's) without loading the farm.
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const SKILLS := ["cooking", "crafting"]
const UPGRADES := ["queue", "feeder"]
## The verbs `tools` work (server TOOL_VERBS).
const TOOL_VERBS := ["harvest", "sow", "water"]
const COMMANDS := ["process", "collect_goods", "craft", "buy_farm_upgrade", "set_trap", "collect_trap"]
## The most fish trap slots (server MAX_TRAPS).
const MAX_TRAPS := 8
## The most items one `process` / `craft` makes; the most entries in a building's queue (server MAX_PROCESS_COUNT, MAX_JOBS).
const MAX_COUNT := 999
const MAX_JOBS := 400
const MAX_ID := 2147483647

## The rules' `processing` with the server's bounds (processing.ts parseProcessingRules), whole numbers made ints: {} when absent,
## null when out of them. `buildings` are the rules' (parsed) building types.
static func parse(raw: Variant, buildings: Dictionary, skill_ids: Array, sell_prices: Dictionary = {}) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not _whole(raw.get("queue_hours"), 1, 24 * 7) or not raw.get("xp") is Dictionary \
			or not _whole(raw.xp.get("base"), 0, 1000) or not _whole(raw.xp.get("per_seconds"), 60, 86400) \
			or not raw.get("buildings") is Dictionary or not raw.get("recipes") is Dictionary or raw.recipes.is_empty():
		return null
	var out := {"queue_hours": int(raw.queue_hours), "xp": {"base": int(raw.xp.base), "per_seconds": int(raw.xp.per_seconds)},
		"buildings": {}, "recipes": {}}
	for type in raw.buildings:
		var b = buildings.get(type)
		if not b is Dictionary or raw.buildings[type] not in SKILLS or b.has("livestock") or b.has("fruit"): return null
		out.buildings[type] = str(raw.buildings[type])
	for id in raw.recipes:
		var r = raw.recipes[id]
		if not _is_id(id) or not r is Dictionary or not out.buildings.has(r.get("building")) or not _whole(r.get("seconds"), 1, 86400) \
				or not _whole(r.get("level"), 1, 99):
			return null
		var items = _items(r.get("items"))
		if items == null or items.has(id): return null
		out.recipes[id] = {"building": str(r.building), "items": items, "seconds": int(r.seconds), "level": int(r.level)}
	if raw.has("crafts_at"):
		if not out.buildings.has(raw.crafts_at): return null
		out.crafts_at = str(raw.crafts_at)
	if raw.has("crafts"):
		if not raw.crafts is Dictionary or not out.has("crafts_at"): return null
		out.crafts = {}
		for id in raw.crafts:
			var c = raw.crafts[id]
			if not _is_id(id) or not c is Dictionary or (c.has("item") and not _is_id(c.item)) or not _whole(c.get("min_level"), 1, 99) \
					or not _whole(c.get("crafting"), 1, 99) or not _whole(c.get("xp"), 0, 10000) or (c.has("nth") and not _whole(c.nth, 1, 99)):
				return null
			var items = _items(c.get("items"))
			if items == null: return null
			var craft := {"items": items, "min_level": int(c.min_level), "crafting": int(c.crafting), "xp": int(c.xp)}
			if c.has("item"): craft.item = str(c.item)
			if c.has("nth"): craft.nth = int(c.nth)
			out.crafts[id] = craft
	if raw.has("tools"):
		if not raw.tools is Dictionary: return null
		out.tools = {}
		for verb in raw.tools:
			var list = raw.tools[verb]
			if verb not in TOOL_VERBS or not list is Array or list.is_empty(): return null
			out.tools[verb] = []
			for t in list:
				if not t is Dictionary or not _is_id(t.get("item")) or not _whole(t.get("cells"), 2, 9): return null
				out.tools[verb].append({"item": str(t.item), "cells": int(t.cells)})
	# SEN-C-830 (R20): the feed bucket's portions a meal's Energy covers; the gold bell collar's price rise.
	if raw.has("feeding"):
		var f = raw.feeding
		if not f is Dictionary or not _is_id(f.get("item")) or not _whole(f.get("portions"), 2, 99): return null
		out.feeding = {"item": str(f.item), "portions": int(f.portions)}
	if raw.has("sell_bonus"):
		if not raw.sell_bonus is Array: return null
		out.sell_bonus = []
		for b in raw.sell_bonus:
			if not b is Dictionary or not _is_id(b.get("item")) or not b.get("goods") is Array or b.goods.is_empty() \
					or not (b.goods as Array).all(func(g): return _is_id(g) and sell_prices.has(g)) or not _whole(b.get("percent"), 1, 1000):
				return null
			out.sell_bonus.append({"item": str(b.item), "goods": (b.goods as Array).map(func(g): return str(g)), "percent": int(b.percent)})
	if raw.has("traps"):
		var t = raw.traps
		if not t is Dictionary or not _is_id(t.get("item")) or not _is_id(t.get("bait")) or not _whole(t.get("seconds"), 60, 7 * 86400) \
				or not _whole(t.get("fish"), 1, 20) or not _whole(t.get("xp"), 0, 1000):
			return null
		out.traps = {"item": str(t.item), "bait": str(t.bait), "seconds": int(t.seconds), "fish": int(t.fish), "xp": int(t.xp)}
	if raw.has("upgrades"):
		if not raw.upgrades is Dictionary: return null
		out.upgrades = {}
		for u in raw.upgrades:
			var rule = raw.upgrades[u]
			if u not in UPGRADES or not rule is Dictionary or not _whole(rule.get("hours"), 1, 24 * 7) or not _whole(rule.get("coins"), 0, 1000000) \
					or not _whole(rule.get("min_level"), 1, 99):
				return null
			var items = _items(rule.get("items"))
			if items == null: return null
			var up := {"hours": int(rule.hours), "coins": int(rule.coins), "items": items, "min_level": int(rule.min_level)}
			if rule.has("skills"):
				if not rule.skills is Dictionary: return null
				up.skills = {}
				for s in rule.skills:
					if s not in skill_ids or not _whole(rule.skills[s], 1, 99): return null
					up.skills[s] = int(rule.skills[s])
			out.upgrades[u] = up
	return out

## 1–8 items, 1–999 of each ({item: n} with ints), or null.
static func _items(raw: Variant) -> Variant:
	if not raw is Dictionary or raw.is_empty() or raw.size() > 8: return null
	var out := {}
	for item in raw:
		if not _is_id(item) or not _whole(raw[item], 1, 999): return null
		out[item] = int(raw[item])
	return out

# ------------------------------------------------------------------ save (server jobsOf, farmUpgradesOf)

## A building's saved queue with malformed entries dropped (their inputs were taken), numbers made ints; null when not a list.
static func jobs_of(raw: Variant) -> Variant:
	if not raw is Array: return null
	var out := []
	for j in raw:
		if not j is Dictionary or not _is_id(j.get("recipe")) or not _whole(j.get("count"), 1, MAX_COUNT) or not _whole(j.get("seconds"), 1, 86400) \
				or not _number(j.get("start_at")) or not j.get("items") is Dictionary:
			continue
		var items := {}
		var ok := true
		for item in j.items:
			if not _is_id(item) or not _whole(j.items[item], 1, 999): ok = false
			else: items[item] = int(j.items[item])
		if not ok: continue
		out.append({"recipe": str(j.recipe), "count": int(j.count), "seconds": int(j.seconds), "start_at": int(j.start_at), "items": items})
		if out.size() >= MAX_JOBS: break
	return out

## The save's trap slots, a malformed one read as empty (null); null when not a list (server trapsOf).
static func traps_of(raw: Variant) -> Variant:
	if not raw is Array: return null
	var out := []
	for t in (raw as Array).slice(0, MAX_TRAPS):
		var ok: bool = t is Dictionary and _number(t.get("set_at")) and t.get("fish") is Array and (t.fish as Array).size() <= 20 \
			and (t.fish as Array).all(_is_id)
		out.append({"set_at": int(t.set_at), "fish": (t.fish as Array).duplicate()} if ok else null)
	return out

## The fish a trap can catch (server trapPool): in the fishing rules, at the Fishing level or below, needing no rod or bait.
static func trap_pool(rules: Dictionary, state: Dictionary) -> Array:
	var f: Dictionary = rules.get("fishing", {})
	var level := Skills.level(rules, state, "fishing")
	var levels: Dictionary = rules.get("skills", {}).get("fishing", {}).get("fish", {})
	return f.get("fish", {}).keys().filter(func(fish): return int(levels.get(fish, 1)) <= level and not f.get("fish_needs", {}).has(fish))

## A slot's state for the pier's panel: "" empty, "waiting" or "ready" at `now`; with its `ready_at`.
static func trap_slot(rules: Dictionary, state: Dictionary, i: int) -> Dictionary:
	var traps = traps_of(state.get("traps"))
	var slot = traps[i] if traps is Array and i < (traps as Array).size() else null
	if slot == null: return {}
	return {"set_at": int(slot.set_at), "ready_at": int(slot.set_at) + int(rules.processing.traps.seconds) * 1000, "fish": slot.fish}

## The save's bought upgrades with malformed entries dropped; {} when none.
static func upgrades_of(raw: Variant) -> Dictionary:
	var out := {}
	if not raw is Dictionary: return out
	for u in raw:
		if u in UPGRADES and _number(raw[u]): out[u] = int(raw[u])
	return out

# ------------------------------------------------------------------ facts (server processing.ts)

## When the last item of `job` is done.
static func job_end(job: Dictionary) -> int:
	return int(job.start_at) + int(job.count) * int(job.seconds) * 1000

## How many items of `job` are done at `now`.
static func job_done(job: Dictionary, now: int) -> int:
	var span := now - int(job.start_at)
	if span <= 0: return 0
	return mini(int(job.count), span / (int(job.seconds) * 1000))

## When the building's queue is done (`now` for an empty one).
static func queue_end(building: Dictionary, now: int) -> int:
	var t := now
	for j: Dictionary in building.get("jobs", []): t = maxi(t, job_end(j))
	return t

## When the next item is done; -1 when everything is done or nothing is queued.
static func next_ready_at(building: Dictionary, now: int) -> int:
	for j: Dictionary in building.get("jobs", []):
		var done := job_done(j, now)
		if done < int(j.count): return int(j.start_at) + (done + 1) * int(j.seconds) * 1000
	return -1

## Items done and waiting in the building.
static func goods_ready(building: Dictionary, now: int) -> int:
	var n := 0
	for j: Dictionary in building.get("jobs", []): n += job_done(j, now)
	return n

## The items done and waiting in the building by recipe, in the queue's order: [[recipe, n]].
static func goods_by_recipe(building: Dictionary, now: int) -> Array:
	var out: Array = []
	for j: Dictionary in building.get("jobs", []):
		var done := job_done(j, now)
		if done <= 0: continue
		if not out.is_empty() and out.back()[0] == j.recipe: out.back()[1] += done
		else: out.append([str(j.recipe), done])
	return out

static func has_upgrade(state: Dictionary, upgrade: String) -> bool:
	return upgrades_of(state.get("farm_upgrades")).has(upgrade)

## The hours a processing building's queue may reach (R22): the queue upgrade's once bought.
static func queue_hours(rules: Dictionary, state: Dictionary) -> int:
	var p: Dictionary = rules.get("processing", {})
	var up: Dictionary = p.get("upgrades", {}).get("queue", {})
	return int(up.hours) if not up.is_empty() and has_upgrade(state, "queue") else int(p.get("queue_hours", 0))

## The hours a trough with `base` hours holds (R37): the auto feeder's once bought; `base` -1 is none (no trough rule).
static func trough_hours(rules: Dictionary, state: Dictionary, base: int) -> int:
	var up: Dictionary = rules.get("processing", {}).get("upgrades", {}).get("feeder", {})
	return int(up.hours) if base >= 0 and not up.is_empty() and has_upgrade(state, "feeder") else base

## One collected item's experience before decay (R5): `base`, 1 more each `per_seconds` of machine time.
static func recipe_xp(p: Dictionary, rec: Dictionary) -> int:
	return int(p.xp.base) + int(rec.seconds) / int(p.xp.per_seconds)

## The skill a processing building of `type` records, "" for any other building.
static func workshop_skill(rules: Dictionary, type: String) -> String:
	return str(rules.get("processing", {}).get("buildings", {}).get(type, ""))

## The item a craft makes.
static func craft_item(id: String, craft: Dictionary) -> String:
	return str(craft.get("item", id))

## The recipes a building of `type` makes, in the rules' order.
static func recipes_at(rules: Dictionary, type: String) -> Array:
	var out: Array = []
	var recipes: Dictionary = rules.get("processing", {}).get("recipes", {})
	for id: String in recipes: if str(recipes[id].building) == type: out.append(id)
	return out

## SEN-C-831 (final plan R18: the board's requests ask for processed goods, none the farm is too low to make): the goods the farm can
## make now, in the rules' order (server processing.ts makeableGoods). One can be made when its building stands on some plot
## (`other_buildings` too), the building's skill is open and at the recipe's level, and every input has a source: another recipe the
## same way, a crop at its Farming level (`skills.farming`), a fruit of a tree standing, an animal product of a building standing.
## Anything the rules give no source (honey, duck eggs… not live yet) cannot.
static func makeable_goods(rules: Dictionary, state: Dictionary) -> Array:
	var p: Dictionary = rules.get("processing", {})
	if p.is_empty(): return []
	var memo := {}
	var out: Array = []
	for id: String in p.recipes:
		if _can_make(rules, state, id, 0, memo): out.append(id)
	return out

static func _can_make(rules: Dictionary, state: Dictionary, id: String, depth: int, memo: Dictionary) -> bool:
	if memo.has(id): return bool(memo[id])
	var rec: Dictionary = rules.processing.recipes[id]
	var skill: String = rules.processing.buildings[rec.building]
	var ok := _built(state, str(rec.building)) and str(Skills.open_refusal(rules, state, skill).code).is_empty() \
		and Skills.level(rules, state, skill) >= int(rec.level)
	if ok:
		for item: String in rec.items:
			if not _sourced(rules, state, item, depth, memo):
				ok = false
				break
	memo[id] = ok
	return ok

static func _sourced(rules: Dictionary, state: Dictionary, item: String, depth: int, memo: Dictionary) -> bool:
	if rules.processing.recipes.has(item): return depth < 8 and _can_make(rules, state, item, depth + 1, memo)
	if rules.get("crops", {}).has(item):
		# SEN-C-780: a crop sown with a rare material (the golden pumpkin's gold seed) is no source: the seed only drops now and then.
		if Rare.is_rare(rules, str(rules.crops[item].seed)): return false
		return Skills.level(rules, state, "farming") >= int(rules.get("skills", {}).get("farming", {}).get(item, 1))
	for type: String in rules.get("buildings", {}):
		var b: Dictionary = rules.buildings[type]
		if (b.get("fruit", {}).get("item") == item or b.get("livestock", {}).get("product") == item) and _built(state, type): return true
	return false

## A building of `type` stands on one of the player's plots (SEN-C-779: the others' in `other_buildings`).
static func _built(state: Dictionary, type: String) -> bool:
	for b in state.get("buildings", []):
		if b is Dictionary and b.get("type") == type: return true
	return (state.get("other_buildings", []) as Array).has(type)

## SEN-C-831 (final plan R18 "flour, yarn and the like are kept as inputs; Sell All skips them"): a processed good another recipe takes
## as an input (wheat flour, beet sugar, yarn…). Jasmine's counter offers only Sell (one at a time) for it, no Sell All.
static func is_material(rules: Dictionary, id: String) -> bool:
	var recipes: Dictionary = rules.get("processing", {}).get("recipes", {})
	if not recipes.has(id): return false
	for r: Dictionary in recipes.values():
		if (r.items as Dictionary).has(id): return true
	return false

## SEN-C-777 (R20): how many cells one press of `verb` (harvest / sow; SEN-C-830 water, the sprinkler) works with the best tool for it in the bag (the rules'
## `tools`), 1 without one. The server sees each cell's own command.
static func tool_cells(rules: Dictionary, state: Dictionary, verb: String) -> int:
	var most := 1
	for t: Dictionary in rules.get("processing", {}).get("tools", {}).get(verb, []):
		if int(state.get("bag", {}).get(t.item, 0)) > 0: most = maxi(most, int(t.cells))
	return most

## Whether a command of this shape is accepted (server parseProcessingCommand).
static func schema(c: Dictionary) -> bool:
	match str(c.get("type", "")):
		"process": return _whole(c.get("building"), 1, MAX_ID) and _is_id(c.get("recipe")) and _whole(c.get("count"), 1, MAX_COUNT)
		"collect_goods": return _whole(c.get("building"), 1, MAX_ID)
		"craft": return _whole(c.get("building"), 1, MAX_ID) and _is_id(c.get("craft")) and _whole(c.get("count"), 1, MAX_COUNT)
		"buy_farm_upgrade": return c.get("upgrade") is String and str(c.upgrade).length() <= 64
		"set_trap", "collect_trap": return _whole(c.get("trap"), 0, MAX_TRAPS - 1)
	return false

## Why `n` of `recipe` cannot be queued in `building` now (server processRefusal, the same order), {code: ""} when it can:
## NOT_WORKSHOP, UNKNOWN_RECIPE, WRONG_BUILDING {building}, CONDITION_NOT_MET {level, min_level, skill}, SKILL_LOW {skill, level,
## need}, QUEUE_FULL {hours, free_seconds}, NOT_ENOUGH {item, have, need} in the recipe's order.
static func process_refusal(rules: Dictionary, state: Dictionary, building: Dictionary, recipe: String, n: int, now: int) -> Dictionary:
	var p: Dictionary = rules.get("processing", {})
	var skill := workshop_skill(rules, str(building.get("type", "")))
	if p.is_empty() or skill.is_empty(): return {"code": "NOT_WORKSHOP", "detail": {"building": int(building.get("id", 0))}}
	if not p.recipes.has(recipe): return {"code": "UNKNOWN_RECIPE", "detail": {"recipe": recipe}}
	var rec: Dictionary = p.recipes[recipe]
	if str(rec.building) != str(building.type): return {"code": "WRONG_BUILDING", "detail": {"building": str(rec.building)}}
	var locked := Skills.open_refusal(rules, state, skill)
	if not str(locked.code).is_empty(): return locked
	var level := Skills.level(rules, state, skill)
	if level < int(rec.level): return {"code": "SKILL_LOW", "detail": {"skill": skill, "level": level, "need": int(rec.level)}}
	var hours := queue_hours(rules, state)
	var free := maxi(0, (now + hours * 3600000 - queue_end(building, now)) / 1000)
	if int(rec.seconds) * n > free or (building.get("jobs", []) as Array).size() >= MAX_JOBS:
		return {"code": "QUEUE_FULL", "detail": {"hours": hours, "free_seconds": free}}
	var bag: Dictionary = state.get("bag", {})
	for item: String in rec.items:
		var have := int(bag.get(item, 0))
		if have < int(rec.items[item]) * n: return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": have, "need": int(rec.items[item]) * n}}
	return {"code": "", "detail": {}}

## How many more of `recipe` the building can queue now (its queue's time and the bag both count; 0 when none): the panel's Fill.
static func process_room(rules: Dictionary, state: Dictionary, building: Dictionary, recipe: String, now: int) -> int:
	var rec: Dictionary = rules.get("processing", {}).get("recipes", {}).get(recipe, {})
	if rec.is_empty() or not str(process_refusal(rules, state, building, recipe, 1, now).code).is_empty(): return 0
	var free := (now + queue_hours(rules, state) * 3600000 - queue_end(building, now)) / 1000
	var most := mini(MAX_COUNT, free / int(rec.seconds))
	var bag: Dictionary = state.get("bag", {})
	for item: String in rec.items: most = mini(most, int(bag.get(item, 0)) / int(rec.items[item]))
	return maxi(0, most)

## Takes the building's goods done into the bag in the queue's order, each paying its experience (server collectGoods); the
## items not done stay queued (a half-done batch moves on). The count taken. Writes `state` and `building` in place.
static func collect_goods(rules: Dictionary, state: Dictionary, building: Dictionary, now: int, with_xp := true) -> int:
	var p: Dictionary = rules.get("processing", {})
	var skill := workshop_skill(rules, str(building.get("type", "")))
	var got := 0
	var left: Array = []
	for j: Dictionary in building.get("jobs", []):
		var done := job_done(j, now)
		if done > 0:
			state.bag[j.recipe] = int(state.bag.get(j.recipe, 0)) + done
			got += done
			var rec: Dictionary = p.get("recipes", {}).get(j.recipe, {})
			if with_xp and not skill.is_empty() and not rec.is_empty():
				for i in done: Skills.earn(rules, state, skill, float(recipe_xp(p, rec)), int(rec.level), "make:%s" % j.recipe)
		if done < int(j.count):
			var rest: Dictionary = j.duplicate(true)
			rest.count = int(j.count) - done
			rest.start_at = int(j.start_at) + done * int(j.seconds) * 1000
			left.append(rest)
	if left.is_empty(): building.erase("jobs")
	else: building.jobs = left
	return got

## What demolishing `building` at `now` does to its queue (server demolishJobs; SEN-Q-1254 A “正在产的那份没了”): {gives: the goods
## done and the inputs of the items not begun, {item: n}; lost: the item in hand, {recipe: 1} or {}}.
static func demolish_preview(building: Dictionary, now: int) -> Dictionary:
	var gives := {}
	var lost := {}
	var jobs: Array = building.get("jobs", [])
	var first := true
	for j: Dictionary in jobs:
		var done := job_done(j, now)
		if done > 0: gives[j.recipe] = int(gives.get(j.recipe, 0)) + done
		var left := int(j.count) - done
		if left <= 0: continue
		var start := int(j.start_at) + done * int(j.seconds) * 1000
		var hand := 1 if first and start <= now else 0
		first = false
		if hand > 0: lost[j.recipe] = 1
		for item: String in j.items: gives[item] = int(gives.get(item, 0)) + int(j.items[item]) * (left - hand)
	return {"gives": gives, "lost": lost}

## Demolishing `building` (server demolishJobs): its goods done collected (with their experience), the item in hand lost, the
## inputs of the items not begun back into the bag; its queue gone. In place.
static func demolish_jobs(rules: Dictionary, state: Dictionary, building: Dictionary, now: int) -> void:
	collect_goods(rules, state, building, now)
	var jobs: Array = building.get("jobs", [])
	for k in jobs.size():
		var j: Dictionary = jobs[k]
		var hand := 1 if k == 0 and int(j.start_at) <= now else 0
		for item: String in j.items: state.bag[item] = int(state.bag.get(item, 0)) + int(j.items[item]) * (int(j.count) - hand)
	building.erase("jobs")

## SEN-C-830 (V-2898 point 2; server crafted): whether an n-th `craft` is made: `craft:<id>` in the first-make record, or the bag
## holding its `nth` (a save from before C-830). False for one without `nth`.
static func crafted(rules: Dictionary, state: Dictionary, craft: String) -> bool:
	var c: Dictionary = rules.get("processing", {}).get("crafts", {}).get(craft, {})
	if c.is_empty() or not c.has("nth"): return false
	return Skills.skills_of(state.get("skills")).firsts.has("craft:%s" % craft) \
		or int(state.get("bag", {}).get(craft_item(craft, c), 0)) >= int(c.nth)

## The craft making the `nth` of `item`, "" when none (server nthCraft).
static func _nth_craft(rules: Dictionary, item: String, nth: int) -> String:
	var crafts: Dictionary = rules.get("processing", {}).get("crafts", {})
	for id: String in crafts:
		if int(crafts[id].get("nth", 0)) == nth and craft_item(id, crafts[id]) == item: return id
	return ""

## Why `n` of `craft` cannot be made at `building` now (server craftRefusal, the same order), {code: ""} when it can: NOT_WORKBENCH,
## UNKNOWN_CRAFT, CONDITION_NOT_MET (Crafting not open; the farm level {level, min_level}), SKILL_LOW, BAD_COUNT (an n-th one: one
## at a time), ALREADY_OWNED {item} (made), NEED_PREVIOUS {item, have (how many made), need}, NOT_ENOUGH.
static func craft_refusal(rules: Dictionary, state: Dictionary, building: Dictionary, craft: String, n: int) -> Dictionary:
	var p: Dictionary = rules.get("processing", {})
	if not p.has("crafts") or str(p.get("crafts_at", "")) != str(building.get("type", "")):
		return {"code": "NOT_WORKBENCH", "detail": {"building": int(building.get("id", 0))}}
	if not p.crafts.has(craft): return {"code": "UNKNOWN_CRAFT", "detail": {"craft": craft}}
	var c: Dictionary = p.crafts[craft]
	var locked := Skills.open_refusal(rules, state, "crafting")
	if not str(locked.code).is_empty(): return locked
	var farm_level := int(state.get("level", 1))
	if farm_level < int(c.min_level): return {"code": "CONDITION_NOT_MET", "detail": {"level": farm_level, "min_level": int(c.min_level)}}
	var level := Skills.level(rules, state, "crafting")
	if level < int(c.crafting): return {"code": "SKILL_LOW", "detail": {"skill": "crafting", "level": level, "need": int(c.crafting)}}
	var item := craft_item(craft, c)
	var bag: Dictionary = state.get("bag", {})
	if c.has("nth"):
		if n != 1: return {"code": "BAD_COUNT", "detail": {"craft": craft, "max": 1}}
		if crafted(rules, state, craft): return {"code": "ALREADY_OWNED", "detail": {"item": item}}
		var made := 0
		while made < int(c.nth) - 1:
			var prev := _nth_craft(rules, item, made + 1)
			if prev.is_empty() or not crafted(rules, state, prev): break
			made += 1
		if made < int(c.nth) - 1: return {"code": "NEED_PREVIOUS", "detail": {"item": item, "have": made, "need": int(c.nth) - 1}}
	for x: String in c.items:
		var have := int(bag.get(x, 0))
		if have < int(c.items[x]) * n: return {"code": "NOT_ENOUGH", "detail": {"item": x, "have": have, "need": int(c.items[x]) * n}}
	return {"code": "", "detail": {}}

## The craft that makes the next of `item` now: the lowest n-th one not made yet (SEN-C-830: by the first-make record, crafted),
## else one without `nth`; "" when none (all made).
static func next_craft(rules: Dictionary, state: Dictionary, item: String) -> String:
	var crafts: Dictionary = rules.get("processing", {}).get("crafts", {})
	var best := ""
	for id: String in crafts:
		var c: Dictionary = crafts[id]
		if craft_item(id, c) != item: continue
		if not c.has("nth"): return id
		if not crafted(rules, state, id) and (best.is_empty() or int(c.nth) < int(crafts[best].nth)): best = id
	return best

## Why `upgrade` cannot be bought now (server farmUpgradeRefusal, the same order), {code: ""} when it can: UNKNOWN_UPGRADE,
## ALREADY_BUILT, CONDITION_NOT_MET {level, min_level}, SKILL_LOW {skill, level, need}, NOT_ENOUGH, NOT_ENOUGH_COINS.
static func upgrade_refusal(rules: Dictionary, state: Dictionary, upgrade: String) -> Dictionary:
	var rule: Dictionary = rules.get("processing", {}).get("upgrades", {}).get(upgrade, {}) if upgrade in UPGRADES else {}
	if rule.is_empty(): return {"code": "UNKNOWN_UPGRADE", "detail": {"upgrade": upgrade}}
	if has_upgrade(state, upgrade): return {"code": "ALREADY_BUILT", "detail": {"upgrade": upgrade}}
	var level := int(state.get("level", 1))
	if level < int(rule.min_level): return {"code": "CONDITION_NOT_MET", "detail": {"level": level, "min_level": int(rule.min_level)}}
	var short := Skills.short_of(rules, state, rule.get("skills", {}))
	if not short.is_empty(): return {"code": "SKILL_LOW", "detail": short}
	var bag: Dictionary = state.get("bag", {})
	for item: String in rule.items:
		if int(bag.get(item, 0)) < int(rule.items[item]):
			return {"code": "NOT_ENOUGH", "detail": {"item": item, "have": int(bag.get(item, 0)), "need": int(rule.items[item])}}
	if int(state.get("coins", 0)) < int(rule.coins): return {"code": "NOT_ENOUGH_COINS", "detail": {"coins": int(state.get("coins", 0)), "need": int(rule.coins)}}
	return {"code": "", "detail": {}}

## A trap command on `next` (server trapCommand, the same order): set_trap CONDITION_NOT_MET (Fishing not open), NO_TRAP {trap,
## owned}, TRAP_SET {ready_at}, NO_BAIT {item}, NO_FISH; collect_trap TRAP_EMPTY {trap}, NOT_READY {ready_at}. `parcel_id` keys the
## server's fallback throw.
static func trap_command(rules: Dictionary, next: Dictionary, c: Dictionary, now: int, parcel_id: String) -> Dictionary:
	var t: Dictionary = rules.get("processing", {}).get("traps", {})
	if t.is_empty(): return {"code": "NO_TRAPS", "detail": {}}
	var i := int(c.trap)
	var read = traps_of(next.get("traps"))
	var traps: Array = read if read is Array else []
	var slot = traps[i] if i < traps.size() else null
	if str(c.type) == "set_trap":
		var locked := Skills.open_refusal(rules, next, "fishing")
		if not str(locked.code).is_empty(): return locked
		var owned := int(next.bag.get(t.item, 0))
		if i >= owned: return {"code": "NO_TRAP", "detail": {"trap": i, "owned": owned}}
		if slot != null: return {"code": "TRAP_SET", "detail": {"ready_at": int(slot.set_at) + int(t.seconds) * 1000}}
		if int(next.bag.get(t.bait, 0)) <= 0: return {"code": "NO_BAIT", "detail": {"item": str(t.bait)}}
		var pool := trap_pool(rules, next)
		if pool.is_empty(): return {"code": "NO_FISH", "detail": {}}
		_take(next.bag, str(t.bait), 1)
		while traps.size() <= i: traps.append(null)
		var fish := []
		for k in int(t.fish): fish.append(pool[Kitchen.hash32("%s:trap:%d:%d:%d" % [parcel_id, i, now, k]) % pool.size()])
		traps[i] = {"set_at": now, "fish": fish}
		next.traps = traps
		return {"code": "", "detail": {}}
	if slot == null: return {"code": "TRAP_EMPTY", "detail": {"trap": i}}
	var ready := int(slot.set_at) + int(t.seconds) * 1000
	if now < ready: return {"code": "NOT_READY", "detail": {"ready_at": ready}}
	var levels: Dictionary = rules.get("skills", {}).get("fishing", {}).get("fish", {})
	var top := 1
	for fish in trap_pool(rules, next): top = maxi(top, int(levels.get(fish, 1)))
	for fish in slot.fish:
		next.bag[fish] = int(next.bag.get(fish, 0)) + 1
		Skills.earn(rules, next, "fishing", float(t.xp), top)
	traps[i] = null
	while not traps.is_empty() and traps.back() == null: traps.pop_back()
	if traps.is_empty(): next.erase("traps")
	else: next.traps = traps
	return {"code": "", "detail": {}}

## One processing command on `next` (apply's copy), changed only on success: {code, detail}, code "" when done. No Energy (R5).
## The traps' commands too (trap_command).
static func command(rules: Dictionary, next: Dictionary, c: Dictionary, now: int, parcel_id := "") -> Dictionary:
	var p: Dictionary = rules.get("processing", {})
	if p.is_empty(): return {"code": "NO_PROCESSING", "detail": {}}
	if str(c.type) in ["set_trap", "collect_trap"]: return trap_command(rules, next, c, now, parcel_id)
	if str(c.type) == "buy_farm_upgrade":
		var refusal := upgrade_refusal(rules, next, str(c.upgrade))
		if not str(refusal.code).is_empty(): return refusal
		var rule: Dictionary = p.upgrades[c.upgrade]
		for item: String in rule.items: _take(next.bag, item, int(rule.items[item]))
		next.coins = int(next.coins) - int(rule.coins)
		var ups := upgrades_of(next.get("farm_upgrades"))
		ups[str(c.upgrade)] = now
		next.farm_upgrades = ups
		return {"code": "", "detail": {}}
	var b := {}
	for x: Dictionary in next.buildings:
		if int(x.id) == int(c.building): b = x
	if b.is_empty(): return {"code": "NO_BUILDING", "detail": {"building": int(c.building)}}
	match str(c.type):
		"process":
			var recipe := str(c.recipe)
			var n := int(c.count)
			var refusal := process_refusal(rules, next, b, recipe, n, now)
			if not str(refusal.code).is_empty(): return refusal
			var rec: Dictionary = p.recipes[recipe]
			for item: String in rec.items: _take(next.bag, item, int(rec.items[item]) * n)
			var jobs: Array = b.get("jobs", [])
			var last: Dictionary = jobs.back() if not jobs.is_empty() else {}
			# Queued after the queue's end; the same recipe, seconds and inputs at its end joins that batch while it stays within MAX_COUNT.
			if not last.is_empty() and last.recipe == recipe and int(last.seconds) == int(rec.seconds) and job_end(last) >= now \
					and int(last.count) + n <= MAX_COUNT \
					and last.items == rec.items:
				last.count = int(last.count) + n
			else:
				jobs.append({"recipe": recipe, "count": n, "seconds": int(rec.seconds), "start_at": queue_end(b, now), "items": rec.items.duplicate()})
			b.jobs = jobs
		"collect_goods":
			if workshop_skill(rules, str(b.type)).is_empty(): return {"code": "NOT_WORKSHOP", "detail": {"building": int(b.id)}}
			if goods_ready(b, now) < 1:
				var at := next_ready_at(b, now)
				return {"code": "NOTHING_READY", "detail": {"ready_at": at if at >= 0 else null}}
			collect_goods(rules, next, b, now)
		"craft":
			var craft := str(c.craft)
			var n := int(c.count)
			var refusal := craft_refusal(rules, next, b, craft, n)
			if not str(refusal.code).is_empty(): return refusal
			var rule: Dictionary = p.crafts[craft]
			for item: String in rule.items: _take(next.bag, item, int(rule.items[item]) * n)
			var item := craft_item(craft, rule)
			next.bag[item] = int(next.bag.get(item, 0)) + n
			for i in n: Skills.earn(rules, next, "crafting", float(rule.xp), int(rule.crafting), "craft:%s" % craft)
			# SEN-C-830: the first-make record (earn keeps none without skill rules); a tool is made once by it.
			var st := Skills.skills_of(next.get("skills"))
			if not st.firsts.has("craft:%s" % craft):
				st.firsts.append("craft:%s" % craft)
				next.skills = st
	return {"code": "", "detail": {}}

## SEN-C-830 (R20, server energy.ts feedEnergy): the Energy `n` meals into a trough cost: `energy.costs.feed` each, or with the feed
## bucket in the bag (`feeding.item`) one each `feeding.portions` meals, rounded up.
static func feed_energy(rules: Dictionary, n: int, bag: Dictionary) -> int:
	var each := int(rules.get("energy", {}).get("costs", {}).get("feed", 0))
	var tool: Dictionary = rules.get("processing", {}).get("feeding", {})
	if not tool.is_empty() and int(bag.get(tool.item, 0)) > 0: return each * ceili(float(n) / float(tool.portions))
	return each * n

static func _take(bag: Dictionary, item: String, n: int) -> void:
	bag[item] = int(bag.get(item, 0)) - n
	if int(bag[item]) <= 0: bag.erase(item)

static func _is_id(value: Variant) -> bool:
	return value is String and RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(value) != null

static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))

static func _whole(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) \
		and float(value) >= low and float(value) <= high
