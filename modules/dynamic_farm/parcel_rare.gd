extends RefCounted
## SEN-C-780 (batch 7, owner SEN-Q-1201 A; C-748 final §12, R41): rare materials from high-level actions, mirroring server
## rare.ts bit for bit (shared cases tests/dynamic_farm/fixtures/rare_cases.json, tools/dev/dynamic_farm/rare_cases.ts).
##   - One rare material a skill (`rare.items`: Farming a gold seed, Fishing a pearl, Foraging amber, Ranching a lucky bell,
##     Mining a rough gem). Pizza, Cooking, Crafting and Smelting drop none.
##   - A try is one of the skill's actions (ParcelSkills' hooks): a harvested cell, a fruit, a picked-up animal product, a
##     gathered or cleared thing, a cast settled after the bite (ParcelFishing). Its content level is the one decay uses.
##   - Below `min_content` (8) nothing is rolled or counted. From it a try gives one at `base_percent` + `step_percent` ×
##     (content − min_content) percent (content capped at skills.max_level, 20: 4%), in basis points (basis_points); the
##     roll % 10000 below that gives one.
##   - The pity (`pity`, 150): each rare material counts the tries since its last one (`since`); at pity − 1 (149 in a row)
##     the next always gives one, and the count starts again (until_sure: how far off; not shown, SEN-C-780#7).
##   - The roll: hash32("<parcel id>:rare:<rolls>") with the save's roll count, as the server without a key rolls. On the live
##     server it is HMAC-SHA256 of the save's own 32-byte key (SEN-C-848 rolls.ts; set on claiming or entering, never sent to
##     the client; V-2962: the same batch sent again rolls the same, so it cannot be rerolled) and the reply's save holds the result.
## The save's `rare` = {since: {material: tries}, rolls} goes with the player, as the server reads it (rare_of).
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")

const SKILLS := ["farming", "ranching", "foraging", "fishing", "mining"]
## The pity is counted but not shown (PM's copy on SEN-C-780#7, SEN-C-45: no extra working on screen).
const MAX_COUNT := 1000000000

## `rare` with the server's bounds (rare.ts parseRareRules), numbers made ints / floats; {} without it; null out of them.
## `top` is skills.max_level (99 without skills); `sell_prices` the economy's (a rare material sells for nothing).
static func parse(raw: Variant, top: int, sell_prices: Dictionary) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not ParcelFarm.whole_in(raw.get("min_content"), 1, top) or not _real(raw.get("base_percent"), 0.0, 100.0) \
			or not _real(raw.get("step_percent"), 0.0, 100.0) or not ParcelFarm.whole_in(raw.get("pity"), 1, 100000) \
			or not raw.get("items") is Dictionary or (raw.items as Dictionary).is_empty():
		return null
	var out := {"min_content": int(raw.min_content), "base_percent": float(raw.base_percent), "step_percent": float(raw.step_percent),
		"pity": int(raw.pity), "items": {}}
	if basis_points(out, top, top) > 10000: return null
	for skill in raw.items:
		var item = raw.items[skill]
		if not skill in SKILLS or not item is String or not _is_id(item) or out.items.values().has(item) or sell_prices.has(item): return null
		out.items[skill] = item
	return out

static func _real(v: Variant, lo: float, hi: float) -> bool:
	return (v is float or v is int) and is_finite(float(v)) and float(v) >= lo and float(v) <= hi

## [a-z0-9_-]{1,64} (the server's ID_RE).
static func _is_id(v: String) -> bool:
	return v.length() >= 1 and v.length() <= 64 and _ascii_id(v)

static func _ascii_id(v: String) -> bool:
	for c in v:
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-"): return false
	return true

## A try's chance at content `content`, in basis points (0 below min_content; content capped at `top`).
static func basis_points(q: Dictionary, top: int, content: int) -> int:
	if content < int(q.min_content): return 0
	return roundi((float(q.base_percent) + float(q.step_percent) * float(mini(content, top) - int(q.min_content))) * 100.0)

## The save's `rare`, malformed parts read as nothing rolled (server rareOf). A new Dictionary.
static func rare_of(raw: Variant) -> Dictionary:
	var out := {"since": {}, "rolls": 0}
	if not raw is Dictionary: return out
	if raw.get("since") is Dictionary:
		for id in raw.since:
			if id is String and _is_id(id) and ParcelFarm.whole_in(raw.since[id], 1, MAX_COUNT): out.since[id] = int(raw.since[id])
	if ParcelFarm.whole_in(raw.get("rolls"), 0, MAX_COUNT): out.rolls = int(raw.rolls)
	return out

## Whether `item` is a rare material (one of rare.items).
static func is_rare(rule_set: Dictionary, item: String) -> bool:
	return (rule_set.get("rare", {}).get("items", {}) as Dictionary).values().has(item)

## The rare material `skill` drops ("" for none).
static func item_of(rule_set: Dictionary, skill: String) -> String:
	return str(rule_set.get("rare", {}).get("items", {}).get(skill, ""))

## Tries to the sure one (1: the next always gives one); -1 when `item` is no rare material.
static func until_sure(rule_set: Dictionary, state: Dictionary, item: String) -> int:
	if not is_rare(rule_set, item): return -1
	var pity := int(rule_set.rare.pity)
	return pity - mini(pity - 1, int(rare_of(state.get("rare")).since.get(item, 0)))

## `times` tries of `skill` at content `content` (state's `rare` and bag changed in place); returns how many it gave.
## Nothing changes without rare rules, for a skill that drops none or below min_content. `parcel`: the hash's parcel id.
static func roll(rule_set: Dictionary, state: Dictionary, skill: String, content: int, times := 1, parcel := "") -> int:
	var q: Dictionary = rule_set.get("rare", {})
	var item := item_of(rule_set, skill)
	var k: Dictionary = rule_set.get("skills", {})
	if q.is_empty() or item.is_empty() or k.is_empty() or times < 1: return 0
	var chance := basis_points(q, int(k.max_level), content)
	if chance <= 0: return 0
	var st := rare_of(state.get("rare"))
	var got := 0
	for i in times:
		var n := ParcelFarm.hash32("%s:rare:%d" % [parcel, int(st.rolls)])
		st.rolls = mini(MAX_COUNT, int(st.rolls) + 1)
		var since := int(st.since.get(item, 0))
		if since + 1 >= int(q.pity) or n % 10000 < chance:
			got += 1
			st.since.erase(item)
		else:
			st.since[item] = since + 1
	state.rare = st
	if got > 0:
		if not state.has("bag") or not state.bag is Dictionary: state.bag = {}
		state.bag[item] = int(state.bag.get(item, 0)) + got
	return got
