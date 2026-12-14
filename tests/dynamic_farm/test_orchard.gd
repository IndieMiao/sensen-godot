extends SceneTree
## SEN-C-775 (the dynamic farm's batch 2, C-748 final §6–7): the client copy of the fruit trees, saplings and fertilizer
## against the server on the shared cases (fixtures/orchard_cases.json, also run by server/test/parcels/farm2.test.ts),
## then the farm's keys for them (Pick on a tree's cells, the Fertilize capsule on a sown cell), the feed key's trough fill,
## the twelve new crops drawn as their stand-ins, the new items' names, the fruit trees' art, and R2's level gifts. C-775#48: a sapling
## goes down from its Farming level (the book's card says so), a pick keeps a round's part, the fertilizer's throw is kept.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_orchard.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const CropArt = preload("res://modules/dynamic_farm/parcel_crop_art.gd")
const CASES := "res://tests/dynamic_farm/fixtures/orchard_cases.json"
## 2026-11-23 04:00 UTC: the player day turns 8 hours later.
const T0 := 1795406400000
const HOUR := 3600000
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
	_keys()
	_feed_room()
	_crops_and_items()
	_level_gifts()
	print("ORCHARD_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped trees, saplings and fertilizer; malformed ones refuse the rules as the server's.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.buildings.lemon_tree.fruit == {"item": "fruit_lemon", "amount": 3, "every_days": 1, "max_hang": 2, "farming": 6, "xp": 2}
		and rules.buildings.lemon_tree.sapling == {"coins": 800, "growth": 1.1, "min_level": 6, "farming": 6}
		and rules.buildings.apple_tree.fruit.every_days == 2 and rules.buildings.avocado_tree.sapling.min_level == 13,
		"rules: the lemon, apple and avocado trees and their saplings (C-748 final §6)")
	_check(rules.fertilizer == {"coins": 5, "bonus_percent": 25, "farming": 6}, "rules: fertilizer 5 coins, 25 % more, Farming 6")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(change: Callable) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		change.call(copy)
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call(func(_r): pass), "rules: the shipped rules parse")
	_check(bad.call(func(r): r.buildings.lemon_tree.fruit.every_days = 0), "rules: a fruit every 0 days refused")
	_check(bad.call(func(r): r.buildings.lemon_tree.erase("fruit")), "rules: a sapling without a fruit tree refused")
	_check(bad.call(func(r): r.buildings.lemon_tree.sapling.growth = 0.5), "rules: a sapling growth under 1 refused")
	_check(bad.call(func(r): r.fertilizer = {"coins": 5, "farming": 6}), "rules: a fertilizer without its bonus refused")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 30, "orchard cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "crops": r.state.crops, "bag": r.state.bag, "coins": r.state.coins,
			"energy": r.state.energy, "skills": r.state.get("skills")} if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "orchard case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "orchard case '%s': the input save is untouched" % c.name)

## The farm's keys: a tree's cells offer Pick (Growing until a turn ripens it); a sown cell offers the Fertilize capsule at
## Farming 6 with 5 coins, else Flatten as before.
func _keys() -> void:
	var rules := ParcelFarm.rules()
	var farm := _farm(6, 6)
	var day := ParcelFarm.day_index(rules, T0)
	farm.buildings = [{"id": 1, "type": "lemon_tree", "model": "lemon_tree", "x": 10, "y": 10, "width": 2, "depth": 2, "rotation": 0,
		"built_at": T0, "fruit_day": day}]
	var data := {"by_cell": {}}
	for x in 40:
		for y in 40: data.by_cell[Vector2i(x, y)] = true
	var waiting := Space.action(rules, data, {}, {}, farm, Vector2i(11, 11), T0 + HOUR)
	_check(waiting.verb == "pick" and waiting.refusal == Space.NOT_RIPE and int(waiting.ripe_in_ms) == 7 * HOUR,
		"tree: Pick waits for the 04:00 turn (%s)" % [waiting])
	var ripe := Space.action(rules, data, {}, {}, farm, Vector2i(10, 11), T0 + 9 * HOUR)
	_check(ripe.verb == "pick" and ripe.refusal == "" and ripe.command == {"type": "pick_fruit", "building": 1} and ParcelFarm.energy_cost(rules, ripe.command) == 1,
		"tree: after the turn Pick for 1 Energy")
	farm.tilled = ["1,1"]
	farm.crops = {"1,1": {"crop": "crop_carrot", "planted_at": T0, "ripe_at": T0 + 60000, "watered_at": T0}}
	farm.bag.hoe_starter = 1
	var second := Space.second_action(rules, data, {}, farm, Vector2i(1, 1))
	_check(second.verb == "fertilize" and second.command == {"type": "fertilize", "cell": "1,1"} and ParcelFarm.energy_cost(rules, second.command) == 0,
		"sown cell at Farming 6: the Fertilize capsule, free of Energy")
	farm.crops["1,1"].fertilized = true
	_check(Space.second_action(rules, data, {}, farm, Vector2i(1, 1)).verb == "flatten", "fertilized: Flatten as before")
	farm.crops["1,1"].erase("fertilized")
	farm.coins = 4
	_check(Space.second_action(rules, data, {}, farm, Vector2i(1, 1)).verb == "flatten", "4 coins: Flatten")
	_check(Space.second_action(rules, data, {}, _farm(6, 5).merged({"tilled": ["1,1"], "crops": farm.crops, "bag": {"hoe_starter": 1}}, true),
		Vector2i(1, 1)).verb == "flatten", "Farming 5: Flatten")
	# C-775#48: the Lv6 gift's card in the blueprint book reads its Farming level until Farming is there.
	var Book: GDScript = load("res://scenes/dynamic_farm/blueprint_book.gd")
	var name_of := func(id: String) -> String: return id
	var icon_of := func(_id: String) -> Texture2D: return null
	var gift := func(farming: int) -> String:
		var f := _farm(6, farming)
		f.bag = {"sapling_lemon": 1}
		var cards: Array = Book.entries_for(rules, f, name_of, icon_of).filter(func(e): return e.type == "lemon_tree")
		return str(cards[0].reason) if not cards.is_empty() else "<none>"
	_check(gift.call(5) == "Farming Lv6 needed" and gift.call(6) == "", "the lemon sapling's card: `Farming Lv6 needed` at Farming 5, placeable at 6")

## The feed key fills the trough: the room, the portions in the bag and the Energy, the least of them.
func _feed_room() -> void:
	var rules := ParcelFarm.rules()
	var farm := _farm(2, 1)
	var coop := {"id": 1, "type": "coop", "animals": ["hen_white", "hen_brown", "hen_white"]}
	farm.buildings = [coop]
	farm.bag = {"crop_carrot": 100}
	_check(ParcelFarm.feed_room(rules, farm, coop, 200) == 60, "feed: three hens hold 60 meals")
	_check(ParcelFarm.feed_room(rules, farm, coop, 7) == 7, "feed: 7 Energy, 7 meals")
	farm.bag.crop_carrot = 12
	_check(ParcelFarm.feed_room(rules, farm, coop, 200) == 12, "feed: 12 carrots, 12 meals")
	var r := ParcelFarm.apply(rules, farm, [{"type": "feed", "building": 1, "count": 12}], T0)
	_check(r.ok and r.state.drops.size() == 12 and not r.state.bag.has("crop_carrot") and int(r.state.energy.value) == ParcelFarm.max_energy(rules, farm) - 12,
		"feed: one press of 12 meals, 12 Energy")
	var barn := {"id": 2, "type": "barn", "animals": []}
	farm.buildings = [barn]
	_check(ParcelFarm.feed_room(rules, farm, barn, 200) == 0 and ParcelFarm.feed_refusal(rules, farm, barn, T0) == "NO_ANIMALS", "feed: an empty barn, none")

## The twelve new crops are drawn (as their stand-ins), the new items named; the fruit trees stand as the farm's trees.
func _crops_and_items() -> void:
	var rules := ParcelFarm.rules()
	for crop: String in rules.crops:
		_check(CropArt.drawn({"crop": crop}), "%s is drawn" % crop)
		_check(not ParcelItems.name_of(crop).is_empty() and not ParcelItems.name_of(str(rules.crops[crop].seed)).is_empty(), "%s and its seed are named" % crop)
	_check(CropArt.entries().crop_tomato[0] == CropArt.CROPS.crop_strawberry[0] and (CropArt.entries().crop_tomato as Array).size() == 3,
		"the tomato grows as the strawberry, tinted")
	for type in ["lemon_tree", "apple_tree", "avocado_tree"]:
		var b: Dictionary = rules.buildings[type]
		_check(Building.kind(type).has("asset") and not ParcelItems.name_of(str(b.blueprint)).is_empty() and not ParcelItems.name_of(str(b.fruit.item)).is_empty(),
			"%s: art, its sapling and fruit named" % type)

## R2: a level gift in the rules goes into the bag for each level crossed. SEN-C-797: the shipped gifts (the list SEN-C-797#6,
## the owner's SEN-Q-1300; server/test/parcels/level_gifts.test.ts checks the whole table against C-748 §5), the toast a level
## up shows as PM finalised it (SEN-C-797#11), and a level that opens nothing and gives nothing saying nothing.
func _level_gifts() -> void:
	var rules := ParcelFarm.rules()
	_check(Skills.gifts(rules, "fishing", 2) == {"bait_lure": 3} and Skills.gifts(rules, "farming", 20) == {"sapling_avocado": 1}
		and Skills.gifts(rules, "fishing", 3).is_empty() and Skills.gifts(rules, "pizza", 2).is_empty(), "gifts: shipped as the list")
	var named := true
	for key: String in rules.skills.level_gifts:
		for id: String in rules.skills.level_gifts[key]: named = named and not ParcelItems.name_of(id).is_empty()
	_check(named, "gifts: every gift's item has a name in the bag")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	raw.skills.level_gifts = {"farming:2": {"seed_pea": 2}, "farming:3": {"seed_lettuce": 1}}
	var gifted := ParcelFarm.parse_rules(raw)
	_check(not gifted.is_empty() and gifted.skills.level_gifts["farming:2"] == {"seed_pea": 2}, "gifts: parsed")
	var farm := _farm(1, 1)
	farm.skills = {"xp": {"farming": 60.0}, "firsts": []}
	Skills.earn(gifted, farm, "farming", 12.0, 16, "crop_artichoke")
	_check(int(farm.bag.get("seed_pea", 0)) == 2 and not farm.bag.has("seed_lettuce"), "gifts: crossing Lv2 gives Lv2's")
	Skills.earn(gifted, farm, "farming", 100.0, 16)
	_check(int(farm.bag.get("seed_lettuce", 0)) == 1 and int(farm.bag.get("seed_pea", 0)) == 2, "gifts: then Lv3's, once each")
	Skills.earn(gifted, farm, "farming", 1.0, 16)
	_check(int(farm.bag.get("seed_lettuce", 0)) == 1 and int(farm.bag.get("seed_pea", 0)) == 2, "gifts: more at the same level gives none")
	for bad: Dictionary in [{"farming:1": {"seed_pea": 2}}, {"mining:6": {"stone": 1}}, {"farming:21": {"seed_pea": 1}}]:
		raw.skills.level_gifts = bad
		_check(ParcelFarm.parse_rules(raw).is_empty(), "gifts: refused below Lv2 or past the skill's cap: %s" % str(bad))
	# Several levels at once (Foraging from nothing): each crossed level's gift, as the server gives them.
	var wild := {"bag": {}, "level": 1, "skills": {"xp": {}, "firsts": []}}
	Skills.earn(rules, wild, "foraging", 100.0, 1)
	var after := Skills.level(rules, wild, "foraging")
	var want := {}
	for lv in range(2, after + 1):
		var items: Dictionary = Skills.gifts(rules, "foraging", lv)
		for id: String in items: want[id] = int(want.get(id, 0)) + int(items[id])
	_check(after >= 6 and wild.bag == want and int(want.get("wild_herb", 0)) >= 8, "gifts: several levels crossed, each one's: %s" % str(wild.bag))
	# The toasts (SEN-C-797#11): what opens, then what is given.
	var names := {}
	for id: String in ["bait_lure", "bait_worm", "seed_carrot", "seed_sunflower", "crop_pineapple", "crop_sweet_potato", "sapling_lemon",
			"fish_perch", "fish_bass"]:
		names[id] = ParcelItems.name_of(id)
	var line := func(rule_set: Dictionary, skill: String, from: int, to: int) -> Array:
		var xp_at := func(lv: int) -> float: return 0.0 if lv <= 1 else float(rule_set.skills.list[skill].xp[lv - 2])
		var before := {"level": 15, "skills": {"xp": {skill: xp_at.call(from)}, "firsts": []}}
		var now := {"level": 15, "skills": {"xp": {skill: xp_at.call(to)}, "firsts": []}}
		return Skills.level_ups(rule_set, before, now, names).map(func(up): return Skills.level_up_line(up, ParcelItems.name_of))
	_check(line.call(rules, "fishing", 1, 2) == ["Fishing Lv2 · +3 Spinner Lure"], "toast: a gift alone: %s" % str(line.call(rules, "fishing", 1, 2)))
	_check(line.call(rules, "fishing", 13, 14) == ["Fishing Lv14 · +10 Worm Bait, +10 Spinner Lure"], "toast: two gifts: %s" % str(line.call(rules, "fishing", 13, 14)))
	_check(line.call(rules, "farming", 14, 15) == ["Farming Lv15 · +5 %s" % names.seed_sunflower], "toast: Farming 15's seeds")
	var six := "Farming Lv6 · %s, %s, %s, Fertilizer" % [names.crop_pineapple, names.crop_sweet_potato, names.sapling_lemon]
	_check(line.call(rules, "farming", 5, 6) == [six], "toast: what a level opens: %s" % str(line.call(rules, "farming", 5, 6)))
	raw = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	raw.skills.level_gifts["farming:6"] = {"seed_carrot": 5}
	_check(line.call(ParcelFarm.parse_rules(raw), "farming", 5, 6) == [six + " · +5 %s" % names.seed_carrot], "toast: opened, then the gift")
	_check(line.call(rules, "fishing", 1, 4) == ["Fishing Lv2 · +3 Spinner Lure", "Fishing Lv3 · %s, %s, Spinner Lure" % [names.fish_perch, names.fish_bass],
		"Fishing Lv4 · +5 Spinner Lure"], "toast: each level crossed, lowest first: %s" % str(line.call(rules, "fishing", 1, 4)))
	# SEN-C-797#8: a level the map fills but the game has not made yet (Foraging 3's big trees, Mining 3's boulders) gives and says nothing.
	_check(line.call(rules, "foraging", 2, 3).is_empty() and line.call(rules, "mining", 2, 3).is_empty() and line.call(rules, "cooking", 2, 3).is_empty(),
		"toast: none for a level with nothing in the game yet")

func _farm(level: int, farming: int) -> Dictionary:
	var rules := ParcelFarm.rules()
	var xp := 0 if farming <= 1 else int(rules.skills.list.farming.xp[farming - 2])
	return ParcelFarm.normalize({"v": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0 - 30 * 86400000,
		"coins": 100, "level": level, "energy": {"value": ParcelFarm.max_energy(rules, {"level": level}), "at": T0, "rested_on": null},
		"skills": {"xp": {"farming": xp}, "firsts": []}})

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
