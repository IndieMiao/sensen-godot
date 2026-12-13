extends RefCounted
## SEN-C-754 (the dynamic farm's batch 1; the owner's SEN-Q-1201 A, C-748's final plan §3–5 and §11): the client copy of
## server/src/parcels/skills.ts, the same rules (`skills` in assets/farm/data/dynamic_farm.json) and the same arithmetic.
## Nine skills, each with its own experience table (`list.<skill>.xp`: the total to reach Lv2, Lv3, …), up to `max_level`
## (20; Mining 5 until the mine, `list.mining.max_level`). Every action trains its own skill: a harvested cell its crop's
## sowing Energy (Farming), a picked-up egg / milk / wool 3 / 6 / 6 (Ranching), a point of Energy a point gathering or
## clearing (trees, flowers, weeds and bushes Foraging; rocks and yard stones Mining: LOCK-02 review, SEN-Q-1231 / 1232),
## a landed fish 8 (Fishing), a dish 10, the first 12 of a player day (Cooking). One decay for all: base ÷ (1 + (gap ÷ 2)²),
## gap = min(level, the newest content the farm can do now up to the level) − the content's level, never below 0 (content
## held back by the farm's level, a building, a rod or a kitchen upgrade does not count). Below the next farm
## level's need for the skill (`farm_levels[].skills`) no decay and ×3. The first harvest of a crop and the first dish of
## a recipe give 10 more, once. Experience keeps three decimals (no random rounding; SEN-C-754#22), shown floored.
## R6: `list.<skill>.open` is the farm level a skill opens at (none: not yet, Smelting); `shown` the level its card shows
## on the profile from (Foraging 5, Mining 7). The save's `skills` {xp, firsts, cook_day?, cooked_today?} (absent: nothing
## earned yet). Pizza's level and experience are the pizzeria's own (SEN-C-753); only its table is here, for the profile.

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
	var c = raw.get("cooking")
	if not c is Dictionary or not _real(c.get("xp"), 0, 10000) or not _whole(c.get("daily"), 0, 1000) or not c.get("tiers") is Dictionary: return null
	out.cooking = {"xp": float(c.xp), "daily": int(c.daily), "tiers": {}}
	for tier in c.tiers:
		if not tier is String or RegEx.create_from_string("^[1-9]\\d?$").search(tier) == null or not _whole(c.tiers[tier], 1, 99): return null
		out.cooking.tiers[tier] = int(c.tiers[tier])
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
## tackle's `fishing.goods.<item>.min_level`, a seed's crop `min_level`; 1 when none).
static func _obtainable(rule_set: Dictionary, state: Dictionary, item: String, min_level := 1) -> bool:
	if int(state.get("bag", {}).get(item, 0)) > 0: return true
	if not rule_set.get("economy", {}).get("buy_prices", {}).has(item): return false
	var goods: Dictionary = rule_set.get("fishing", {}).get("goods", {}).get(item, {})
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
		"cooking":
			var bought: Dictionary = state.get("kitchen", {}).get("upgrades", {}) if state.get("kitchen") is Dictionary else {}
			var tiers := {}
			for r in rule_set.get("kitchen", {}).get("recipes", {}).values():
				if not r.has("unlock") or bought.has(str(r.unlock)): tiers[str(int(r.tier))] = true
			for t in k.cooking.tiers: if tiers.has(t): out.append(int(k.cooking.tiers[t]))
	return out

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

static func _add(state: Dictionary, id: String, amount: float) -> void:
	if not amount > 0.0: return
	var st := skills_of(state.get("skills"))
	st.xp[id] = minf(MAX_XP, _round3(float(st.xp.get(id, 0.0)) + amount))
	state.skills = st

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
	_add(state, id, amount)

static func on_harvest(rule_set: Dictionary, state: Dictionary, crop: String) -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if k.is_empty() or not rule_set.crops.has(crop): return
	earn(rule_set, state, "farming", float(rule_set.crops[crop].energy), int(k.farming.get(crop, 1)), crop)

static func on_pick_up(rule_set: Dictionary, state: Dictionary, item: String) -> void:
	var p = rule_set.get("skills", {}).get("products", {}).get(item)
	if p != null: earn(rule_set, state, "ranching", float(p[1]), int(p[0]))

static func on_gather(rule_set: Dictionary, state: Dictionary, kind: String, energy: int) -> void:
	var g = rule_set.get("skills", {}).get("gather", {}).get(kind)
	if g != null: earn(rule_set, state, g[0], float(energy), int(g[1]))

static func on_clear(rule_set: Dictionary, state: Dictionary, role: Variant, energy: int) -> void:
	if not role is String: return
	var c = rule_set.get("skills", {}).get("clear", {}).get(role)
	if c != null: earn(rule_set, state, c[0], float(energy), int(c[1]))

static func on_landed(rule_set: Dictionary, state: Dictionary, fish: String) -> void:
	var k: Dictionary = rule_set.get("skills", {})
	if not k.is_empty(): earn(rule_set, state, "fishing", float(k.fishing.xp), int(k.fishing.fish.get(fish, 1)))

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
