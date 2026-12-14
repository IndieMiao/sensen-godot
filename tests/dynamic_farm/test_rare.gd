extends SceneTree
## SEN-C-780 (the dynamic farm's batch 7, C-748 final §12, R41): the client copy of the rare materials against the server on the
## shared cases (fixtures/rare_cases.json, also run by server/test/parcels/rare.test.ts) — rolls from content Lv8, the 150-try
## pity, the golden pumpkin, the workbench's rare goods — the shipped numbers, the bag's pages, the sowing key on a
## gold seed and the new items' names and icons.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_rare.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const CASES := "res://tests/dynamic_farm/fixtures/rare_cases.json"
## 2026-11-23 04:00 UTC.
const T0 := 1795406400000
var checks := 0
var failures := 0
## Loaded at run time (its P0 names need the autoloads; test_parcel_fishing.gd does the same).
var ParcelItems: GDScript

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	ParcelItems = load("res://modules/dynamic_farm/parcel_items.gd")
	_rules()
	_cases()
	_rolls()
	_sowing()
	_bag_and_names()
	print("RARE_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped numbers (§12) and malformed rare rules refusing the rules, as the server's.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var q: Dictionary = rules.get("rare", {})
	_check(q == {"min_content": 8, "base_percent": 1.0, "step_percent": 0.25, "pity": 150, "items": {"farming": "gold_seed",
		"fishing": "pearl", "foraging": "amber", "ranching": "lucky_bell", "mining": "gem_rough"}}, "rules: rare at §12's numbers (%s)" % q)
	var table := [8, 10, 12, 14, 16, 18, 20].map(func(c): return Rare.basis_points(q, 20, c))
	_check(table == [100, 150, 200, 250, 300, 350, 400] and Rare.basis_points(q, 20, 7) == 0, "rules: 1% at Lv8 … 4% at Lv20, none below (%s)" % [table])
	_check(rules.crops.crop_golden_pumpkin == {"seed": "gold_seed", "grow_seconds": 14400, "yield": 1, "energy": 5}
		and int(rules.skills.farming.crop_golden_pumpkin) == 11 and int(rules.economy.sell_prices.crop_golden_pumpkin) == 300,
		"rules: the golden pumpkin, a gold seed a cell, Farming 11, 4 hours, 300")
	var c: Dictionary = rules.processing.crafts
	_check(c.amber_lamp == {"items": {"amber": 1}, "min_level": 4, "crafting": 9, "xp": 2}
		and c.bell_chime == {"items": {"lucky_bell": 1}, "min_level": 4, "crafting": 10, "xp": 2}
		and c.pearl_hairpin == {"items": {"pearl": 1}, "min_level": 4, "crafting": 11, "xp": 2}, "rules: the three made again and again")
	for item in q.items.values():
		_check(not rules.economy.sell_prices.has(item) and not rules.economy.buy_prices.has(item), "rules: %s neither sells nor is sold" % item)
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://assets/farm/data/dynamic_farm.json"))
	var bad := func(change: Callable) -> bool:
		var r = raw.duplicate(true)
		change.call(r)
		return ParcelFarm.parse_rules(r).is_empty()
	_check(not bad.call(func(_r): pass), "rules: the shipped rare rules read")
	var breaks := {"min_content 0": func(r): r.rare.min_content = 0, "min_content 21": func(r): r.rare.min_content = 21,
		"pity 0": func(r): r.rare.pity = 0, "over 100%": func(r): r.rare.step_percent = 10, "no items": func(r): r.rare.items = {},
		"pizza": func(r): r.rare.items["pizza"] = "cheese_gem", "twice": func(r): r.rare.items.fishing = "gold_seed",
		"sold": func(r): r.economy.sell_prices["pearl"] = 50}
	for why: String in breaks:
		_check(bad.call(breaks[why]), "rules: malformed rare rules are refused (as the server's parseRareRules): %s" % why)
	var none = raw.duplicate(true)
	none.erase("rare")
	_check(ParcelFarm.parse_rules(none).get("rare") == {}, "rules: no rare, none")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 20, "rare cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), str(shared.parcel_id))
		var got := {"ok": true, "bag": r.state.bag, "coins": r.state.coins, "crops": r.state.crops, "rare": r.state.get("rare")} \
			if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "rare case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "rare case '%s': the input save is untouched" % c.name)

## The pity on its own: 149 tries at Lv8 without one, the 150th gives one; the tries to the sure one as the name line shows them.
func _rolls() -> void:
	var rules := ParcelFarm.rules()
	var state := {"bag": {}, "rare": {"since": {"gold_seed": 147}, "rolls": 0}}
	_check(Rare.until_sure(rules, state, "gold_seed") == 3 and Rare.until_sure(rules, state, "pearl") == 150
		and Rare.until_sure(rules, state, "wood") == -1, "pity: 3 to the sure gold seed, 150 to a pearl, none for Timber")
	var from_148 := {"bag": {}, "rare": {"since": {"gold_seed": 148}, "rolls": 48}}
	Rare.roll(rules, from_148, "farming", 8, 1, "p-rare")   # roll 48 is 263 of 10000: none at 1%
	_check(int(from_148.rare.since.gold_seed) == 149 and Rare.until_sure(rules, from_148, "gold_seed") == 1, "pity: 149 without, the next is sure")
	_check(Rare.roll(rules, from_148, "farming", 8, 1, "p-rare") == 1 and int(from_148.bag.gold_seed) == 1 and not from_148.rare.since.has("gold_seed"),
		"pity: the 150th gives one and the count starts again")
	_check(Rare.roll(rules, from_148, "cooking", 12, 5, "p-rare") == 0 and Rare.roll(rules, from_148, "fishing", 7, 5, "p-rare") == 0
		and int(from_148.rare.rolls) == 50, "rolls: Cooking drops none; a Lv7 spot rolls nothing")
	_check(Rare.rare_of({"since": {"gold_seed": 12, "pearl": -1, "amber": 1.5, "BAD ID": 3, "lucky_bell": 0}, "rolls": "x"})
		== {"since": {"gold_seed": 12}, "rolls": 0}, "save: malformed counts read as none (as the server's rareOf)")

## The key on tilled soil: a picked gold seed below Farming 11 says the level; it is never the fallback seed.
func _sowing() -> void:
	var rules := ParcelFarm.rules()
	var state := ParcelFarm.empty_state()
	state.tilled = ["1,1"]
	state.bag = {"gold_seed": 2}
	state.skills = {"xp": {"farming": float(rules.skills.list.farming.xp[8])}, "firsts": []}   # Farming 10
	var data := {"by_cell": {Vector2i(1, 1): {"zone": "core"}}}
	var act := func(seed: String) -> Dictionary: return Space.action(rules, data, {}, {}, state, Vector2i(1, 1), T0, seed)
	var low: Dictionary = act.call("gold_seed")
	_check(low.refusal == Space.FARMING_LOW and int(low.need) == 11 and low.command.is_empty()
		and load("res://modules/dynamic_farm/processing_copy.gd").SKILL_NEEDED % [Skills.NAMES.farming, int(low.need)] == "Farming Lv11 needed", "sowing: a gold seed at Farming 10 says `Farming Lv11 needed`")
	_check(act.call("").refusal == Space.NO_SEED, "sowing: nothing picked, a gold seed is not the fallback (No seeds)")
	state.bag.seed_carrot = 1
	_check(act.call("").command.get("crop") == "crop_carrot", "sowing: the fallback is the carrot, not the gold seed")
	state.skills.xp.farming = float(rules.skills.list.farming.xp[9])   # Farming 11
	_check(act.call("gold_seed").command == {"type": "sow", "cell": "1,1", "crop": "crop_golden_pumpkin"}, "sowing: at Farming 11 the gold seed sows")
	_check(ParcelFarm.sow_need(rules, "crop_golden_pumpkin") == 11 and ParcelFarm.sow_need(rules, "crop_artichoke") == 0,
		"sowing: only the rare seed's crop wants its level (C-231: a bought seed sows at any level)")

## LOCK-12 scope (SEN-C-780#5): rare materials on Materials, the gold seed on Seeds, the rare goods on Goods; names and icons.
func _bag_and_names() -> void:
	var rules := ParcelFarm.rules()
	var cats := BagPages.categories(rules)
	for id in ["pearl", "amber", "lucky_bell", "gem_rough"]:
		_check((cats.Materials as Array).has(id), "bag: %s is a material" % id)
	_check((cats.Seeds as Array).has("gold_seed") and not (cats.Materials as Array).has("gold_seed"), "bag: the gold seed is on Seeds")
	for id in ["amber_lamp", "bell_chime", "pearl_hairpin"]:
		_check((cats.Goods as Array).has(id) and not (cats.tools as Array).has(id), "bag: %s is a good" % id)
	_check((cats.tools as Array).has("gold_sickle") and (cats.tools as Array).has("rod_pearl") and (cats.tools as Array).has("gold_bell_collar"),
		"bag: the one-off tools lead All")
	var names := {"gold_seed": "Gold Seed", "pearl": "Pearl", "amber": "Amber", "lucky_bell": "Lucky Bell", "gem_rough": "Rough Gem",
		"crop_golden_pumpkin": "Golden Pumpkin", "amber_lamp": "Amber Lamp", "bell_chime": "Bell Chime", "pearl_hairpin": "Pearl Hairpin"}
	for id: String in names:
		_check(ParcelItems.name_of(id) == names[id] and ParcelItems.icon_of(id) != null, "names: %s is `%s` and drawn" % [id, names[id]])
	_check(CropArt.entries().has("crop_golden_pumpkin"), "art: the golden pumpkin grows (as the pumpkin, tinted)")

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
