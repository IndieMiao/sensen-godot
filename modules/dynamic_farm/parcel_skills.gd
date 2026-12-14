extends RefCounted
## SEN-C-754 (the dynamic farm's batch 1; the owner's SEN-Q-1201 A, C-748's final plan §3–5 and §11): the client copy of
## server/src/parcels/skills.ts, the same rules (`skills` in assets/farm/data/dynamic_farm.json) and the same arithmetic.
## Nine skills, each with its own experience table (`list.<skill>.xp`: the total to reach Lv2, Lv3, …), up to `max_level`
## (20; Mining 5 until the mine, `list.mining.max_level`). Every action trains its own skill: a harvested cell its crop's
## sowing Energy (Farming), a picked-up egg / milk / wool 3 / 6 / 6 (Ranching), a point of Energy a point gathering or
## clearing (trees, flowers, weeds and bushes Foraging; rocks and yard stones Mining: LOCK-02 review, SEN-Q-1231 / 1232),
## a landed fish 8 (Fishing), a dish 10, the first 12 of a player day (Cooking). One decay for all: base ÷ (1 + (gap ÷ 2)²),
## gap = min(level, the newest content the farm can do now up to the level) − the content's level, never below 0 (content
## held back by the farm's level, a building, a rod or a kitchen upgrade does not count; SEN-C-853: nor a recipe needing
## a rare material with no source yet, _rares_sourced). Below the next farm
## level's need for the skill (`farm_levels[].skills`) no decay and ×3. The first harvest of a crop and the first dish of
## a recipe give 10 more, once. Experience keeps three decimals (no random rounding; SEN-C-754#22), shown floored.
## R6: `list.<skill>.open` is the farm level a skill opens at (none: not yet, Smelting); `shown` the level its card shows
## on the profile from (Foraging 5, Mining 7). The save's `skills` {xp, firsts, cook_day?, cooked_today?} (absent: nothing
## earned yet). Pizza's level and experience are the pizzeria's own (SEN-C-753); only its table is here, for the profile.
## SEN-C-775 (batch 2): a fruit tree's fruit `fruit.xp` (2) each, content `fruit.farming` (on_fruit), the trees counting as Farming
## content once standing or once the farm reaches their sapling's level; a landed fish by its content level
## (`fishing.xp_by_level`, 8 … 17); tackle sold by Fishing level (`fishing.goods.<item>.fishing`) holds its fish back until then.
## R2 level gifts: `level_gifts["<skill>:<level>"]` go into the bag for every level crossed, up to the skill's cap.
## SEN-C-797: the shipped gifts sit on the levels C-748 §5 opens nothing at (the list SEN-C-797#6, the owner's SEN-Q-1300);
## a level that opens something or gives a gift says so once (level_ups, level_up_line).

## SEN-C-780 (R41): the hooks below are also the rare materials' tries (ParcelRare.roll, the decay's content level); `parcel`
## names the parcel for the roll's hash, as the server without a random source.
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
const SKILLS := ["farming", "ranching", "foraging", "fishing", "cooking", "pizza", "crafting", "mining", "smelting"]
## Player-visible names (LOCK-23 English), as on SEN-C-754#22 until PM finalises them (SEN-C-45).
const NAMES := {"farming": "Farming", "ranching": "Ranching", "foraging": "Foraging", "fishing": "Fishing", "cooking": "Cooking",
	"pizza": "Pizza", "crafting": "Crafting", "mining": "Mining", "smelting": "Smelting"}
## The skill cards' and the upgrade sheet's icons (ParcelItems.icon_of ids: UiArt items or P0 icons).
const ICONS := {"farming": "hoe", "ranching": "egg", "foraging": "wood", "fishing": "rod", "cooking": "pot",
	"pizza": "north_beach_pizzeria", "crafting": "workbench", "mining": "pickaxe", "smelting": "copper_ore"}
const MAX_XP := 1e9

static func _whole(v: Variant, lo: int, hi: int) -> bool:
	return (v is int or (v is float and is_finite(v) and v == floorf(v))) and v >= lo and v <= hi

static func _real(v: Variant, lo: float, hi: float) -> bool:
	return (v is int or (v is float and is_finite(v))) and v >= lo and v <= hi

static func _id(v: Variant) -> bool:
	return v is String and RegEx.create_from_string("^[a-z0-9_-]{1,64}$").search(v) != null

## `skills` with the server's bounds (skills.ts parseSkillRules), numbers made ints / floats; null when out of them.
## `crops`, `fishing` and `kitchen` are the parsed rules' (a Farming entry must be a crop).
static func parse_rules(raw: Variant, crops: Dictionary) -> Variant:
	if not raw is Dictionary or not _whole(raw.get("max_level"), 1, 99) or not _real(raw.get("decay"), 0.01, 100) \
			or not _real(raw.get("stuck_mult"), 1, 100) or not _real(raw.get("first_xp"), 0, 10000) or not raw.get("list") is Dictionary:
		return null
	var top := int(raw.max_level)
	var out := {"max_level": top, "decay": float(raw.decay), "stuck_mult": float(raw.stuck_mult), "first_xp": float(raw.first_xp), "list": {}}
	for id in raw.list:
		if not id in SKILLS: return null
	for id: String in SKILLS:
		var d = raw.list.get(id)
		if not d is Dictionary or (d.has("open") and not _whole(d.open, 1, 99)) or (d.has("shown") and not _whole(d.shown, 1, 99)) \
				or (d.has("max_level") and not _whole(d.max_level, 1, top)) or not d.get("xp") is Array or (d.xp as Array).size() < top - 1:
			return null
		var xp: Array = []
		for i in (d.xp as Array).size():
			if not _whole(d.xp[i], 1, 10000000) or (i > 0 and d.xp[i] <= d.xp[i - 1]): return null
			xp.append(int(d.xp[i]))
		var def := {"xp": xp}
		for field in ["open", "shown", "max_level"]:
			if d.has(field): def[field] = int(d[field])
		out.list[id] = def
	if not raw.get("farming") is Dictionary: return null
	out.farming = {}
	for id in raw.farming:
		if not _id(id) or not crops.has(id) or not _whole(raw.farming[id], 1, 99): return null
		out.farming[id] = int(raw.farming[id])
	if not raw.get("products") is Dictionary: return null
	out.products = {}
	for id in raw.products:
		var p = raw.products[id]
		if not _id(id) or not p is Array or p.size() != 2 or not _whole(p[0], 1, 99) or not _real(p[1], 0, 10000): return null
		out.products[id] = [int(p[0]), float(p[1])]
	for where in ["gather", "clear"]:
		if not raw.get(where) is Dictionary: return null
		out[where] = {}
		for id in raw[where]:
			var p = raw[where][id]
			if not _id(id) or not p is Array or p.size() != 2 or not p[0] in SKILLS or not _whole(p[1], 1, 99): return null
			out[where][id] = [p[0], int(p[1])]
	var f = raw.get("fishing")
	if not f is Dictionary or not _real(f.get("xp"), 0, 10000) or not f.get("fish") is Dictionary: return null
	out.fishing = {"xp": float(f.xp), "fish": {}}
	for id in f.fish:
		if not _id(id) or not _whole(f.fish[id], 1, 99): return null
		out.fishing.fish[id] = int(f.fish[id])
	# SEN-C-775: a fish's experience by its content level.
	if f.has("xp_by_level"):
		if not f.xp_by_level is Dictionary: return null
		out.fishing.xp_by_level = {}
		for lv in f.xp_by_level:
			if not lv is String or RegEx.create_from_string("^[1-9]\\d?$").search(lv) == null or not _real(f.xp_by_level[lv], 0, 10000): return null
			out.fishing.xp_by_level[lv] = float(f.xp_by_level[lv])
	var c = raw.get("cooking")
	if not c is Dictionary or not _real(c.get("xp"), 0, 10000) or not _whole(c.get("daily"), 0, 1000) or not c.get("tiers") is Dictionary: return null
	out.cooking = {"xp": float(c.xp), "daily": int(c.daily), "tiers": {}}
	for tier in c.tiers:
		if not tier is String or RegEx.create_from_string("^[1-9]\\d?$").search(tier) == null or not _whole(c.tiers[tier], 1, 99): return null
		out.cooking.tiers[tier] = int(c.tiers[tier])
	# SEN-C-775 (R2): "<skill>:<level 2–99>" → {item: 1–999}, at least one item; SEN-C-797: no higher than the skill's cap.
	if raw.has("level_gifts"):
		if not raw.level_gifts is Dictionary: return null
		out.level_gifts = {}
		for key in raw.level_gifts:
			var parts: PackedStringArray = str(key).split(":")
			var items = raw.level_gifts[key]
			if parts.size() != 2 or not parts[0] in SKILLS or RegEx.create_from_string("^([2-9]|[1-9]\\d)$").search(parts[1]) == null \
					or int(parts[1]) > cap(out, parts[0]) or not items is Dictionary or items.is_empty():
				return null
			out.level_gifts[key] = {}
			for id in items:
				if not _id(id) or not _whole(items[id], 1, 999): return null
				out.level_gifts[key][id] = int(items[id])
	return out

## The save's skills read as the server reads them (skillsOf): malformed parts left out.
static func skills_of(raw: Variant) -> Dictionary:
	var out := {"xp": {}, "firsts": []}
	if not raw is Dictionary: return out
	if raw.get("xp") is Dictionary:
		for id: String in SKILLS:
			if _real(raw.xp.get(id), 0, MAX_XP): out.xp[id] = raw.xp[id]
	if raw.get("firsts") is Array:
		for x in raw.firsts:
			if x is String and x.length() <= 80 and not out.firsts.has(x): out.firsts.append(x)
	var day = raw.get("cook_day")
	if day is String and RegEx.create_from_string("^\\d{4}-\\d{2}-\\d{2}$").search(day) != null and _whole(raw.get("cooked_today"), 0, 1000000):
		out.cook_day = day
		out.cooked_today = int(raw.cooked_today)
	return out

## A skill's top level (20; Mining 5 until the mine).
static func cap(k: Dictionary, id: String) -> int:
	return int(k.list[id].get("max_level", k.max_level))

## The level at `xp` experience (from 1, at most the cap).
static func level_of_xp(k: Dictionary, id: String, xp: float) -> int:
	var table: Array = k.list[id].xp
	var level := 1
	while level < cap(k, id) and xp >= float(table[level - 1]): level += 1
	return level

static func xp_of(state: Dictionary, id: String) -> float:
	return float(skills_of(state.get("skills")).xp.get(id, 0.0))

static func _farm_level(state: Dictionary) -> int:
	return int(state.level) if _whole(state.get("level"), 1, 1 << 30) else 1

## The skill's level; 1 without skills in the rules.
static func level(rule_set: Dictionary, state: Dictionary, id: String) -> int:
	var k: Dictionary = rule_set.get("skills", {})
	return 1 if k.is_empty() else level_of_xp(k, id, xp_of(state, id))

## The level the next farm level asks of this skill (R4, R10); 0 when none or at the top.
static func gate_of(rule_set: Dictionary, state: Dictionary, id: String) -> int:
	var to := _farm_level(state) + 1
	for l: Dictionary in rule_set.get("farm_levels", []):
		if int(l.level) == to: return int(l.get("skills", {}).get(id, 0))
	return 0

## R3's "can do now" (server obtainable): `item` is in the bag, or Jasmine sells it and the farm is at its level (a
## tackle's `fishing.goods.<item>.min_level`, a seed's crop `min_level`; 1 when none); SEN-C-775: tackle also at its Fishing
## level (`fishing.goods.<item>.fishing`).
static func _obtainable(rule_set: Dictionary, state: Dictionary, item: String, min_level := 1) -> bool:
	if int(state.get("bag", {}).get(item, 0)) > 0: return true
	if not rule_set.get("economy", {}).get("buy_prices", {}).has(item): return false
	var goods: Dictionary = rule_set.get("fishing", {}).get("goods", {}).get(item, {})
	if goods.has("fishing") and level(rule_set, state, "fishing") < int(goods.fishing): return false
	return _farm_level(state) >= maxi(min_level, int(goods.get("min_level", 1)))

## The farm has a livestock building giving `item`, or is at its blueprint's level (server producerOpen). SEN-C-776: the
## coop's blueprint is there from the start (R25), so Ranching's opening level (Lv2) counts too.
static func _producer_open(rule_set: Dictionary, state: Dictionary, item: String) -> bool:
	for type: String in rule_set.buildings:
		var l = rule_set.buildings[type].get("livestock")
		if not l is Dictionary or str(l.get("product", "")) != item: continue
		for b in state.get("buildings", []):
			if b is Dictionary and str(b.get("type", "")) == type: return true
		var bp: Dictionary = rule_set.get("economy", {}).get("blueprints", {}).get(type, {})
		var level := 1 if bp.is_empty() or bool(bp.get("start", false)) else int(bp.get("min_level", 1))
		var ranching := open_level(rule_set, "ranching")
		if ranching > 0 and _farm_level(state) >= maxi(level, ranching): return true
	return false

## The content levels of the sources the farm can do now (server contentLevels): in the rules and not held back by the
## farm's level, a building, a rod or bait, or a kitchen upgrade; Foraging's and Mining's are all on the ground.
static func _content_levels(rule_set: Dictionary, state: Dictionary, id: String) -> Array:
	var k: Dictionary = rule_set.skills
	var out: Array = []
	match id:
		"farming":
			for crop in k.farming:
				if not rule_set.crops.has(crop): continue
				var c: Dictionary = rule_set.crops[crop]
				if _obtainable(rule_set, state, str(c.seed), int(c.get("min_level", 1))): out.append(int(k.farming[crop]))
			# SEN-C-775: a fruit tree standing, or the farm at its sapling's level.
			for type: String in rule_set.get("buildings", {}):
				var b: Dictionary = rule_set.buildings[type]
				if not b.has("fruit"): continue
				var standing := false
				for x in state.get("buildings", []): standing = standing or (x is Dictionary and str(x.get("type", "")) == type)
				if standing or (b.has("sapling") and _farm_level(state) >= int(b.sapling.min_level)): out.append(int(b.fruit.farming))
		"ranching":
			for p in k.products: if _producer_open(rule_set, state, p): out.append(int(k.products[p][0]))
		"foraging", "mining":
			for where in ["gather", "clear"]:
				for key in k[where]: if k[where][key][0] == id: out.append(int(k[where][key][1]))
		"fishing":
			var f: Dictionary = rule_set.get("fishing", {})
			var needs: Dictionary = f.get("fish_needs", {})
			for fish in k.fishing.fish:
				if not f.get("fish", {}).has(fish): continue
				var need: Dictionary = needs.get(fish, {})
				if need.has("rod") and not _obtainable(rule_set, state, str(need.rod)): continue
				if need.has("bait") and not _obtainable(rule_set, state, str(need.bait)): continue
				out.append(int(k.fishing.fish[fish]))
			# SEN-C-796: with spots, the spots one can go to (their rod in reach) whose own fish one of the above is.
			if f.has("spots"):
				var reach := []
				for sp: Dictionary in f.spots:
					if (not sp.has("rod") or _obtainable(rule_set, state, str(sp.rod))) and out.has(int(sp.fishing)): reach.append(int(sp.fishing))
				out = reach
		"cooking":
			var bought: Dictionary = state.get("kitchen", {}).get("upgrades", {}) if state.get("kitchen") is Dictionary else {}
			var tiers := {}
			for r in rule_set.get("kitchen", {}).get("recipes", {}).values():
				if not r.has("unlock") or bought.has(str(r.unlock)): tiers[str(int(r.tier))] = true
			for t in k.cooking.tiers: if tiers.has(t): out.append(int(k.cooking.tiers[t]))
			out.append_array(_workshop_levels(rule_set, state, "cooking"))
		"crafting":
			# SEN-C-777: the workbench's things once the farm is at their level and has a workbench (or its blueprint's level).
			out.append_array(_workshop_levels(rule_set, state, "crafting"))
			var p: Dictionary = rule_set.get("processing", {})
			if p.has("crafts_at") and _workshop_open(rule_set, state, str(p.crafts_at)):
				for c in p.get("crafts", {}).values():
					if _farm_level(state) >= int(c.min_level) and _rares_sourced(rule_set, state, c.items): out.append(int(c.crafting))
	return out

## SEN-C-777: the farm has a processing building of `type` standing, or is at its blueprint's level (server workshopOpen).
static func _workshop_open(rule_set: Dictionary, state: Dictionary, type: String) -> bool:
	for b in state.get("buildings", []):
		if b is Dictionary and str(b.get("type", "")) == type: return true
	var bp: Dictionary = rule_set.get("economy", {}).get("blueprints", {}).get(type, {})
	if bp.is_empty(): return false
	return _farm_level(state) >= (1 if bool(bp.get("start", false)) else int(bp.get("min_level", 1)))

## SEN-C-777 (R3): the levels of `skill`'s processing recipes whose building the farm has (server workshopLevels).
static func _workshop_levels(rule_set: Dictionary, state: Dictionary, skill: String) -> Array:
	var p: Dictionary = rule_set.get("processing", {})
	var out: Array = []
	for r in p.get("recipes", {}).values():
		if str(p.buildings.get(r.building, "")) == skill and _workshop_open(rule_set, state, str(r.building)) \
				and _rares_sourced(rule_set, state, r.items): out.append(int(r.level))
	return out

## SEN-C-853 (R3, as SEN-C-831's "every material has a source" and SEN-C-780's Golden Pumpkin): every rare material in
## `items` has a source now, i.e. the skill dropping it (rare.items) has content the farm can do now at a level that drops it
## (rare.min_content). Amber, the Lucky Bell and the Rough Gem have none yet (Foraging's, Ranching's and Mining's content
## all sit below Lv8), so a recipe needing them is not "can do now"; it counts again once such content exists (server
## raresSourced). Other materials are not looked at.
static func _rares_sourced(rule_set: Dictionary, state: Dictionary, items: Dictionary) -> bool:
	var q: Dictionary = rule_set.get("rare", {})
	var k: Dictionary = rule_set.get("skills", {})
	for item: String in items:
		if q.is_empty() or k.is_empty() or not Rare.is_rare(rule_set, item): continue
		var sourced := false
		for skill: String in q.items:
			if str(q.items[skill]) != item: continue
			for n in _content_levels(rule_set, state, skill): sourced = sourced or Rare.basis_points(q, int(k.max_level), int(n)) > 0
		if not sourced: return false
	return true

## R3: min(level, the newest content the farm can do up to it) − the content's level, never below 0.
static func decay_gap(rule_set: Dictionary, state: Dictionary, id: String, at_level: int, content: int) -> int:
	var top := -1
	for n in _content_levels(rule_set, state, id): if n <= at_level and n > top: top = n
	if top < 0: top = at_level
	return maxi(0, mini(at_level, top) - content)

## R3 / R4: what one `base` of `content` earns now (without the first-time bonus).
static func xp_for(rule_set: Dictionary, state: Dictionary, id: String, base: float, content: int) -> float:
	var k: Dictionary = rule_set.skills
	var at_level := level(rule_set, state, id)
	if at_level < gate_of(rule_set, state, id): return base * float(k.stuck_mult)
	var r := float(decay_gap(rule_set, state, id, at_level, content)) / float(k.decay)
	return base / (1.0 + r * r)

static func _round3(x: float) -> float:
	return round(x * 1000.0) / 1000.0

## Records `amount`; SEN-C-775 (R2): every level crossed gives its `level_gifts` into the bag.
static func _add(rule_set: Dictionary, state: Dictionary, id: String, amount: float) -> void:
	if not amount > 0.0: return
	var st := skills_of(state.get("skills"))
	var before := float(st.xp.get(id, 0.0))
	st.xp[id] = minf(MAX_XP, _round3(before + amount))
	state.skills = st
	var k: Dictionary = rule_set.skills
	var gifts: Dictionary = k.get("level_gifts", {})
	if gifts.is_empty(): return
	for lv in range(level_of_xp(k, id, before) + 1, level_of_xp(k, id, float(st.xp[id])) + 1):
		var items: Dictionary = gifts.get("%s:%d" % [id, lv], {})
		for item: String in items: state.bag[item] = int(state.bag.get(item, 0)) + int(items[item])

## One award by R3 / R4; `first` the first-time key (a crop id, cook:<recipe>), 10 more when not had before.
static func earn(rule_set: Dictionary, state: Dictionary, id: String, base: float, content: int, first := "") -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return
	var amount := xp_for(rule_set, state, id, base, content)
	if not first.is_empty():
		var st := skills_of(state.get("skills"))
		if not st.firsts.has(first):
			st.firsts.append(first)
			state.skills = st
			amount += float(k.first_xp)
	_add(rule_set, state, id, amount)

static func on_harvest(rule_set: Dictionary, state: Dictionary, crop: String, parcel := "") -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty() or not rule_set.crops.has(crop): return
	earn(rule_set, state, "farming", float(rule_set.crops[crop].energy), int(k.farming.get(crop, 1)), crop)
	Rare.roll(rule_set, state, "farming", int(k.farming.get(crop, 1)), 1, parcel)

## SEN-C-775: `fruits` picked off a tree of `type` (Farming, `fruit.xp` each); the first of its fruit 10 more.
## SEN-C-780: a try a fruit.
static func on_fruit(rule_set: Dictionary, state: Dictionary, type: String, fruits: int, parcel := "") -> void:
	var f = rule_set.get("buildings", {}).get(type, {}).get("fruit")
	if not rule_set.get("skills", {}).is_empty() and f is Dictionary:
		earn(rule_set, state, "farming", float(f.xp) * fruits, int(f.farming), str(f.item))
		Rare.roll(rule_set, state, "farming", int(f.farming), fruits, parcel)

static func on_pick_up(rule_set: Dictionary, state: Dictionary, item: String, parcel := "") -> void:
	var p = rule_set.get("skills", {}).get("products", {}).get(item)
	if p == null: return
	earn(rule_set, state, "ranching", float(p[1]), int(p[0]))
	Rare.roll(rule_set, state, "ranching", int(p[0]), 1, parcel)

static func on_gather(rule_set: Dictionary, state: Dictionary, kind: String, energy: int, parcel := "") -> void:
	var g = rule_set.get("skills", {}).get("gather", {}).get(kind)
	if g == null: return
	earn(rule_set, state, g[0], float(energy), int(g[1]))
	Rare.roll(rule_set, state, str(g[0]), int(g[1]), 1, parcel)

static func on_clear(rule_set: Dictionary, state: Dictionary, role: Variant, energy: int, parcel := "") -> void:
	if not role is String: return
	var c = rule_set.get("skills", {}).get("clear", {}).get(role)
	if c == null: return
	earn(rule_set, state, c[0], float(energy), int(c[1]))
	Rare.roll(rule_set, state, str(c[0]), int(c[1]), 1, parcel)

## SEN-C-796: `spot` is the Fishing level of the spot it was caught at (its experience and content level); 0 for none, the fish's level.
static func on_landed(rule_set: Dictionary, state: Dictionary, fish: String, spot := 0) -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return
	var content := spot if spot > 0 else int(k.fishing.fish.get(fish, 1))
	earn(rule_set, state, "fishing", float(k.fishing.get("xp_by_level", {}).get(str(content), k.fishing.xp)), content)

## A dish out of the pot (its recipe's `tier`); `day` the player day.
static func on_dish(rule_set: Dictionary, state: Dictionary, recipe: String, tier: int, day: String) -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return
	var st := skills_of(state.get("skills"))
	var done := int(st.get("cooked_today", 0)) if st.get("cook_day") == day else 0
	st.cook_day = day
	st.cooked_today = done + 1
	state.skills = st
	var first := "cook:%s" % recipe
	if done < int(k.cooking.daily): earn(rule_set, state, "cooking", float(k.cooking.xp), int(k.cooking.tiers.get(str(tier), 1)), first)
	else: earn(rule_set, state, "cooking", 0.0, 1, first)

## R6: the farm level the skill opens at (-1: not yet, Smelting); 1 without skills in the rules.
static func open_level(rule_set: Dictionary, id: String) -> int:
	var k: Dictionary = rule_set.get("skills", {})
	return 1 if k.is_empty() else int(k.list[id].get("open", -1))

## R6: CONDITION_NOT_MET {level, min_level, skill} while the skill is not open, else {code: ""}.
static func open_refusal(rule_set: Dictionary, state: Dictionary, id: String) -> Dictionary:
	var need := open_level(rule_set, id)
	var at := _farm_level(state)
	if need > 0 and at >= need: return {"code": "", "detail": {}}
	return {"code": "CONDITION_NOT_MET", "detail": {"level": at, "min_level": need if need > 0 else null, "skill": id}}

## The first skill short of `need` (the rules' order): {skill, level, need}; {} when all are there.
static func short_of(rule_set: Dictionary, state: Dictionary, need: Dictionary) -> Dictionary:
	for id: String in need:
		var at := level(rule_set, state, id)
		if at < int(need[id]): return {"skill": id, "level": at, "need": int(need[id])}
	return {}

## The profile's skill cards (LOCK-22 review, SEN-Q-1231 / 1232): every skill with an opening level, in SKILLS order,
## but Foraging and Mining only from their `shown` farm level: {key, name, level, progress, open, open_level}; `open`
## false until the farm reaches `open_level` (the card shows it dimmed). Pizza's level and experience are the pizzeria's (`pizza` in the save, SEN-C-753; its table
## `pizza.skill.xp` when the rules have one, else this skill's own).
static func cards(rule_set: Dictionary, raw_rules: Dictionary, state: Dictionary) -> Array:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return []
	var at := _farm_level(state)
	var out: Array = []
	for id: String in SKILLS:
		var def: Dictionary = k.list[id]
		if not def.has("open"): continue
		if def.has("shown") and at < int(def.shown): continue
		var table: Array = def.xp
		var xp := xp_of(state, id)
		var lv := level_of_xp(k, id, xp)
		if id == "pizza":
			var p = state.get("pizza")
			var own = raw_rules.get("pizza", {}).get("skill", {}).get("xp") if raw_rules.get("pizza") is Dictionary else null
			if own is Array and not own.is_empty(): table = own
			xp = float(p.get("xp", 0.0)) if p is Dictionary and _real(p.get("xp"), 0, MAX_XP) else 0.0
			lv = int(p.level) if p is Dictionary and _whole(p.get("level"), 1, 99) else 1
		var progress := 1.0
		if lv - 1 < table.size() and lv < cap(k, id):
			var lo := 0.0 if lv <= 1 else float(table[lv - 2])
			progress = clampf((xp - lo) / maxf(1.0, float(table[lv - 1]) - lo), 0.0, 1.0)
		out.append({"key": id, "name": NAMES[id], "level": lv, "progress": progress, "open": at >= int(def.open), "open_level": int(def.open)})
	return out

## SEN-C-775 (R3's “经验多 / 少 / 很少” on a crop's card; C-754#22 2 ③): how much Farming a harvest of `crop` gives now, as
## the share of its base it earns (decay, ×3 stuck): XP_TAGS[0] `High XP` from 80 %, [1] `Mid XP` from 30 %, else [2]
## `Low XP`; "" without skills or for no crop. As PM finalised them on C-775#43 (C-45).
const XP_TAGS := ["High XP", "Mid XP", "Low XP"]
static func xp_tag(rule_set: Dictionary, state: Dictionary, crop: String) -> String:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty() or not rule_set.get("crops", {}).has(crop): return ""
	var share := xp_for(rule_set, state, "farming", 1.0, int(k.farming.get(crop, 1)))
	return XP_TAGS[0] if share >= 0.8 else XP_TAGS[1] if share >= 0.3 else XP_TAGS[2]

## SEN-C-775 (R2 “只有开了新东西的升级才弹提示”): what `skill` at `at_level` opens, as item names (`names`: id → name; a missing
## id shows itself): Farming's crops and trees at that level and the fertilizer, Ranching's animals (their first and the next
## ones asking that level), Fishing's fish and tackle. [] when the level opens nothing.
static func opened(rule_set: Dictionary, skill: String, at_level: int, names: Dictionary) -> Array:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty(): return []
	var out: Array = []
	var add := func(id: String) -> void:
		var name := str(names.get(id, id))
		if not out.has(name): out.append(name)
	match skill:
		"farming":
			for crop: String in k.farming: if int(k.farming[crop]) == at_level: add.call(crop)
			for type: String in rule_set.get("buildings", {}):
				var b: Dictionary = rule_set.buildings[type]
				if b.has("sapling") and int(b.sapling.farming) == at_level: add.call(str(b.blueprint))
			if int(rule_set.get("fertilizer", {}).get("farming", 0)) == at_level: out.append("Fertilizer")
		"ranching":
			for type: String in rule_set.get("buildings", {}):
				var l: Dictionary = rule_set.buildings[type].get("livestock", {})
				if l.is_empty(): continue
				# SEN-C-825: the batches (R15) carry the Ranching levels SEN-C-795's per-head prices did.
				var gates: Array = [int(l.get("open", {}).get("ranching", 0))] + (l.get("buy", {}).get("batches", []) as Array).map(func(p): return int(p.get("ranching", 0)))
				if gates.has(at_level): add.call(str(l.product))
		"fishing":
			for fish: String in k.fishing.fish: if int(k.fishing.fish[fish]) == at_level: add.call(fish)
			var goods: Dictionary = rule_set.get("fishing", {}).get("goods", {})
			for id: String in goods: if int(goods[id].get("fishing", 0)) == at_level: add.call(id)
	return out

## SEN-C-797 (R2): what reaching `skill` Lv`at_level` puts into the bag, {item: count} in the rules' order; {} for none.
static func gifts(rule_set: Dictionary, skill: String, at_level: int) -> Dictionary:
	return rule_set.get("skills", {}).get("level_gifts", {}).get("%s:%d" % [skill, at_level], {})

## SEN-C-775: the skills that went up from `before` to `after` (two saves), each new level with what it opens and (SEN-C-797)
## what it gives: [{skill, name, level, opened, gifts}] for the levels that open something or give a gift, in SKILLS order,
## lowest level first. A level that does neither says nothing (R2).
static func level_ups(rule_set: Dictionary, before: Dictionary, after: Dictionary, names: Dictionary) -> Array:
	var out: Array = []
	if rule_set.get("skills", {}).is_empty(): return out
	for id: String in SKILLS:
		for lv in range(level(rule_set, before, id) + 1, level(rule_set, after, id) + 1):
			var what := opened(rule_set, id, lv, names)
			var given := gifts(rule_set, id, lv)
			if not what.is_empty() or not given.is_empty():
				out.append({"skill": id, "name": NAMES[id], "level": lv, "opened": what, "gifts": given})
	return out

## SEN-C-797: a level up's toast as PM finalised it (SEN-C-797#11, C-45): `Farming Lv6 · Fertilizer, Lemon Sapling`,
## `Fishing Lv14 · +10 Worm Bait, +10 Spinner Lure`, both parts when a level has both (`… · Fertilizer · +5 Carrot Seeds`).
## `name_of` names a gift's item (id → the bag's name).
const LEVEL_UP := "%s Lv%d"
const GIFT := "+%d %s"
static func level_up_line(up: Dictionary, name_of: Callable) -> String:
	var parts: Array = [LEVEL_UP % [up.name, int(up.level)]]
	if not (up.opened as Array).is_empty(): parts.append(", ".join(up.opened))
	var given: Dictionary = up.get("gifts", {})
	if not given.is_empty(): parts.append(", ".join(given.keys().map(func(id): return GIFT % [int(given[id]), str(name_of.call(id))])))
	return " · ".join(parts)
