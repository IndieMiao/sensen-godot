extends SceneTree
## SEN-C-777 (the dynamic farm's batch 4, C-748 final §8 and §11): the client copy of processing, the workbench, the queue upgrade
## and the auto feeder against the server on the shared cases (fixtures/processing_cases.json, also run by
## server/test/parcels/processing.test.ts), the shipped numbers, the queue's facts the panel reads, the kitchen's new dishes and
## Cooking gates, a farm level's dish in any quality, the bag's Goods page, the new items' names and the buildings' stand-in art.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_processing.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const CASES := "res://tests/dynamic_farm/fixtures/processing_cases.json"
## 2026-11-23 04:00 UTC.
const T0 := 1795406400000
const MIN := 60000
const HOUR := 3600000
var checks := 0
var failures := 0
## Loaded at run time (its P0 names need the autoloads; test_parcel_fishing.gd does the same).
var ParcelItems: GDScript
var KitchenCopy: GDScript
var ProcessingCopy: GDScript

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	ParcelItems = load("res://modules/dynamic_farm/parcel_items.gd")
	KitchenCopy = load("res://modules/dynamic_farm/kitchen_copy.gd")
	ProcessingCopy = load("res://modules/dynamic_farm/processing_copy.gd")
	_rules()
	_cases()
	_queue_facts()
	_kitchen()
	_levels()
	_bag_and_names()
	_goods()
	_own_art()
	print("PROCESSING_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped buildings, recipes, crafts and upgrades; malformed ones refuse the rules as the server's.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var p: Dictionary = rules.get("processing", {})
	_check(p.buildings == {"mill": "cooking", "workbench": "crafting", "oven": "cooking", "jam_pot": "cooking", "dairy": "cooking",
		"loom": "crafting", "tea_house": "cooking", "press": "cooking"}, "rules: seven processing buildings and the workbench")
	_check(p.recipes.size() == 37, "rules: 37 recipes (C-748 final §8)")
	_check(p.recipes.wheat_flour == {"building": "mill", "items": {"crop_wheat": 3}, "seconds": 180, "level": 1}
		and p.recipes.raisins == {"building": "jam_pot", "items": {"crop_grape": 4}, "seconds": 28800, "level": 10}
		and p.recipes.sweater == {"building": "loom", "items": {"cotton_cloth": 1, "yarn": 1}, "seconds": 21600, "level": 8},
		"rules: wheat flour, raisins and the sweater at the table's numbers")
	_check(int(rules.economy.sell_prices.raisins) == 146 and int(rules.economy.sell_prices.golden_pumpkin_pie) == 395,
		"rules: raisins 146 (C-777#9), golden pumpkin pie 395")
	_check(p.queue_hours == 10 and p.xp == {"base": 2, "per_seconds": 1800} and p.crafts_at == "workbench", "rules: 10 hours, 2 + 1 a 30 minutes")
	_check(p.upgrades.queue == {"hours": 16, "coins": 3000, "items": {"wood": 20, "stone": 20}, "min_level": 10, "skills": {"cooking": 11}}
		and p.upgrades.feeder == {"hours": 16, "coins": 2000, "items": {"wood": 20, "stone": 10}, "min_level": 7, "skills": {"ranching": 9}},
		"rules: the queue upgrade and the auto feeder (R22, R37)")
	_check(p.crafts.sickle == {"items": {"stone": 4, "crop_wheat": 10, "wood": 8}, "min_level": 4, "crafting": 1, "xp": 30, "nth": 1}
		and p.crafts.fish_trap_3 == {"item": "fish_trap", "items": {"stone": 8, "wood": 18}, "min_level": 7, "crafting": 6, "xp": 20, "nth": 3}
		and p.crafts.bait_pea == {"items": {"crop_pea": 2}, "min_level": 4, "crafting": 1, "xp": 2},
		"rules: the scythe, the third fish trap and pea bait (R20)")
	_check(rules.buildings.mill.coins == 400 and rules.buildings.mill.materials == {"wood": 10, "stone": 6}
		and rules.buildings.workbench.coins == 0 and rules.buildings.workbench.width == 2
		and rules.economy.blueprints.press == {"start": false, "min_level": 12}, "rules: the mill 400, the workbench 2×2 free of coins, the press Lv12")
	_check(int(rules.economy.buy_prices.copper_ingot) == 60 and int(rules.economy.buy_prices.iron_ingot) == 120, "rules: ingots 60 and 120 (R21)")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(change: Callable) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		change.call(copy)
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call(func(_r): pass), "rules: the shipped rules parse")
	_check(not bad.call(func(r): r.erase("processing")), "rules: none is no processing")
	_check(bad.call(func(r): r.processing.buildings.coop = "cooking"), "rules: a livestock building refused as a workshop")
	_check(bad.call(func(r): r.processing.recipes.bread.building = "coop"), "rules: a recipe at no workshop refused")
	_check(bad.call(func(r): r.processing.recipes.yarn.items = {"yarn": 1}), "rules: a recipe of itself refused")
	_check(bad.call(func(r): r.processing.crafts_at = "coop"), "rules: crafts at no workshop refused")
	_check(bad.call(func(r): r.processing.upgrades.queue.skills = {"baking": 3}), "rules: an upgrade's unknown skill refused")
	_check(bad.call(func(r): r.kitchen.recipes.beet_soup.energy = [30, 35]), "rules: a dish's Energy of two refused")
	_check(bad.call(func(r): r.kitchen.upgrades.extension.cooking = 0), "rules: an upgrade at Cooking 0 refused")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	_check(shared is Dictionary and shared.cases.size() >= 50, "processing cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "bag": r.state.bag, "coins": r.state.coins, "skills": r.state.get("skills"),
			"farm_upgrades": r.state.get("farm_upgrades"), "blueprints_claimed": r.state.blueprints_claimed, "drops": (r.state.drops as Array).size(),
			"pail_water": r.state.pail_water, "traps": r.state.get("traps")} \
			if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "processing case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "processing case '%s': the input save is untouched" % c.name)

## What the panel reads: the queue's end, the next item, the goods waiting, how many more fit, the next craft of a tool.
func _queue_facts() -> void:
	var rules := ParcelFarm.rules()
	var mill := {"id": 2, "type": "mill", "jobs": [{"recipe": "wheat_flour", "count": 5, "seconds": 180, "start_at": T0, "items": {"crop_wheat": 3}},
		{"recipe": "corn_flour", "count": 2, "seconds": 300, "start_at": T0 + 15 * MIN, "items": {"crop_corn": 3}}]}
	_check(Processing.queue_end(mill, T0) == T0 + 25 * MIN and Processing.goods_ready(mill, T0 + 10 * MIN) == 3
		and Processing.next_ready_at(mill, T0 + 10 * MIN) == T0 + 12 * MIN, "queue: ends 25 minutes on, 3 ready at 10 minutes, the 4th at 12")
	_check(Processing.goods_by_recipe(mill, T0 + 21 * MIN) == [["wheat_flour", 5], ["corn_flour", 1]], "queue: goods by recipe in its order")
	_check(Processing.next_ready_at(mill, T0 + HOUR) == -1, "queue: all done, no next")
	var preview := Processing.demolish_preview(mill, T0 + 10 * MIN)
	_check(preview.gives == {"wheat_flour": 3, "crop_wheat": 3, "crop_corn": 6} and preview.lost == {"wheat_flour": 1},
		"demolish (SEN-Q-1254 A): 3 flour done, the 4th in hand lost, the 5th's wheat and the corn back (%s)" % preview)
	var standing := {"buildings": [mill], "drops": [], "bag": {}}
	var back := ParcelFarm.demolish_returns(rules, standing, 2, T0 + 10 * MIN)
	_check(int(back.get("wheat_flour", 0)) == 3 and int(back.get("crop_corn", 0)) == 6 and ParcelFarm.demolish_lost(standing, 2, T0 + 10 * MIN) == {"wheat_flour": 1},
		"the edit mode's demolish card lists the queue's goods and inputs, the item in hand lost (%s)" % back)
	var farm :={"level": 10, "bag": {"crop_wheat": 999}, "skills": {"xp": {"cooking": 1400}, "firsts": []}}
	_check(Processing.process_room(rules, farm, mill, "wheat_flour", T0) == 191, "queue: 191 more flour fit in the 10 hours (25 minutes queued)")
	farm.bag = {"crop_wheat": 7}
	_check(Processing.process_room(rules, farm, mill, "wheat_flour", T0) == 2, "queue: the bag holds back (7 wheat: 2)")
	_check(Processing.process_room(rules, farm, mill, "bread", T0) == 0, "queue: none of another building's recipe")
	farm.farm_upgrades = {"queue": T0}
	_check(Processing.queue_hours(rules, farm) == 16 and Processing.trough_hours(rules, farm, 10) == 10, "queue: 16 hours with the upgrade")
	farm.farm_upgrades = {"feeder": T0}
	_check(Processing.trough_hours(rules, farm, 10) == 16 and Processing.trough_hours(rules, farm, -1) == -1, "the feeder: 16 hours, none without a trough")
	_check(Processing.next_craft(rules, {"bag": {}}, "fish_trap") == "fish_trap" and Processing.next_craft(rules, {"bag": {"fish_trap": 1}}, "fish_trap") == "fish_trap_2"
		and Processing.next_craft(rules, {"bag": {"fish_trap": 3}}, "fish_trap") == "" and Processing.next_craft(rules, {"bag": {"bait_pea": 4}}, "bait_pea") == "bait_pea",
		"crafts: the next fish trap, none after the third, bait again and again")
	_check(Processing.recipes_at(rules, "dairy") == ["butter", "cheese", "goat_cheese"], "recipes at the dairy in the rules' order")
	_check(Processing.recipe_xp(rules.processing, rules.processing.recipes.raisins) == 18, "R5: raisins 2 + 16 for 8 hours")

## SEN-C-777 (C-748 final §8): the new dishes, recipes by tier at Cooking 1 / 3 / 10, the upgrades by Cooking level.
func _kitchen() -> void:
	var rules := ParcelFarm.rules()
	var k: Dictionary = rules.kitchen
	_check(k.recipes.lettuce_salad.sell == [14, 15, 18] and k.recipes.pea_soup.items == {"crop_pea": 2} and k.recipes.beet_soup.energy == [30, 35, 40],
		"kitchen: Lettuce Salad, Pea Soup, Beet Soup")
	_check(Kitchen.meal_value(k, {"kitchen": Kitchen.empty_kitchen()}, "dish_beet_soup", "2026-11-22") == 30
		and Kitchen.meal_value(k, {"kitchen": Kitchen.empty_kitchen()}, "dish_pea_soup@perfect", "2026-11-22") == 30, "kitchen: Beet Soup 30, a Perfect Pea Soup 30")
	var at := func(level: int) -> Dictionary: return {"level": 3, "skills": {"xp": {"cooking": 0 if level <= 1 else int(rules.skills.list.cooking.xp[level - 2])}, "firsts": []}}
	_check(Kitchen.skill_refusal(rules, at.call(2), k.recipes.custard_roll) == {"code": "SKILL_LOW", "detail": {"skill": "cooking", "level": 2, "need": 3}}
		and Kitchen.skill_refusal(rules, at.call(3), k.recipes.custard_roll).is_empty() and Kitchen.skill_refusal(rules, at.call(1), k.recipes.lettuce_salad).is_empty(),
		"kitchen: tier 2 at Cooking 3, the salad at 1")
	var farm: Dictionary = at.call(5)
	farm.merge({"bag": {"wood": 99, "stone": 99}, "coins": 9000, "kitchen": Kitchen.empty_kitchen()}, true)
	_check(Kitchen.upgrade_refusal(k, farm, "warming_cabinet", true, rules) == {"code": "SKILL_LOW", "detail": {"skill": "cooking", "level": 5, "need": 6}}
		and Kitchen.upgrade_refusal(k, farm, "spice_rack", true, rules).is_empty(), "kitchen: the cabinet at Cooking 6, the rack at 3")

## A farm level's dish counts in any quality; Lv5's beet sugar and Lv6's bread are the mill's and oven's.
func _levels() -> void:
	var rules := ParcelFarm.rules()
	_check(ParcelFarm.level_item_ids(rules, "dish_lettuce_salad") == ["dish_lettuce_salad", "dish_lettuce_salad@good", "dish_lettuce_salad@perfect"]
		and ParcelFarm.level_item_have(rules, {"dish_lettuce_salad@good": 2, "dish_lettuce_salad@perfect": 1}, "dish_lettuce_salad") == 3,
		"levels: the salad in any quality")
	_check(ParcelFarm.level_item_ids(rules, "bread") == ["bread"], "levels: bread is bread")
	var made := []
	for l: Dictionary in rules.farm_levels:
		for item: String in l.items: if rules.processing.recipes.has(item): made.append(item)
	_check(made.has("beet_sugar") and made.has("bread") and made.has("raisins") and made.has("juice"), "levels: the goods asked are made")

## The bag's Goods page (LOCK-12, SEN-Q-1231): every recipe's item; the workbench's tools first on All; ingots are materials.
func _bag_and_names() -> void:
	var rules := ParcelFarm.rules()
	var cats := BagPages.categories(rules)
	_check(BagPages.PAGES == ["All", "Seeds", "Materials", "Fish", "Goods", "Animals"], "bag: All · Seeds · Materials · Fish · Goods · Animals (SEN-C-816)")
	# Copy finalised in SEN-C-777#24 and #26: the oven's pie and the kitchen's dish told apart, the tea workshop not the town's Tea House.
	_check(ParcelItems.name_of("pumpkin_pie") == "Pumpkin Pie" and KitchenCopy.dish_name("pumpkin_pie") == "Pumpkin Pie Slice"
		and ParcelItems.name_of("blueprint_tea_house") == "Tea Stall Blueprint" and ProcessingCopy.FILL == "Fill Queue"
		and ProcessingCopy.MADE % [1, "Copper Sickle"] == "+1 Copper Sickle", "copy: Pumpkin Pie / Pumpkin Pie Slice, Tea Stall, Fill Queue, +1")
	# SEN-C-780: and the three the workbench makes from rare materials for selling (test_rare.gd).
	_check((cats.Goods as Array).size() == 40 and (cats.Goods as Array).has("wheat_flour") and (cats.Goods as Array).has("alpaca_blanket"),
		"bag: the Goods page holds the 37 goods and the 3 rare ones")
	_check((cats.tools as Array).has("sickle") and (cats.tools as Array).has("fish_trap") and not (cats.tools as Array).has("bait_pea"),
		"bag: tools and fish traps lead All, bait does not")
	_check((cats.Materials as Array).has("copper_ingot") and (cats.Materials as Array).has("iron_ingot"), "bag: ingots are materials")
	var ids := ["crop_wheat", "bread", "wheat_flour", "sickle", "copper_ingot"]
	_check(BagPages.page_ids(cats, ids, "Goods") == ["bread", "wheat_flour"], "bag: the Goods page in the bag's order")
	_check(BagPages.page_ids(cats, ids, "All")[0] == "sickle", "bag: All has the tools first")
	for id: String in rules.processing.recipes:
		_check(not ParcelItems.name_of(id).is_empty() and ParcelItems.icon_of(id) != null, "names: %s is named and drawn" % id)
	for id in ["sickle", "seed_bag", "big_can", "feed_bucket", "fish_trap", "sickle_2", "sprinkler", "copper_sickle", "water_pump",
			"gold_bell_collar", "rod_pearl", "gold_sickle", "bait_pea", "copper_ingot", "iron_ingot", "dish_lettuce_salad"]:
		_check(not ParcelItems.name_of(id).is_empty(), "names: %s is named" % id)
	for type: String in rules.processing.buildings:
		_check(not Building.kind(type).is_empty() and Building.model(type, Vector2i(3, 3), 0.8) != null, "art: %s stands" % type)

## SEN-C-852 (SEN-C-832#15): each processing building stands as its own model (assets/dynamic_farm/processing/<id>.tscn, its
## own size, no stand-in scale), the press and the dairy apart; a missing file stands in; the processed goods, the workbench's
## makes and the three new dishes show their own item art (icon_item_<id> 128 px, icon_item_dish_<recipe> 256 px).
func _own_art() -> void:
	var rules := ParcelFarm.rules()
	var seen := {}
	for type: String in rules.processing.buildings:
		var path: String = Building.PROCESSING_DIR % type
		_check(Building.scene(type) == path, "art: %s has its own model (%s)" % [type, Building.scene(type)])
		var model := Building.model(type, Vector2i(3, 3), 0.8)
		_check(model != null and model.scene_file_path == path and model.transform.is_equal_approx(Transform3D.IDENTITY),
			"art: %s stands as its scene at its own size" % type)
		_check(not seen.has(Building.scene(type)), "art: %s shares no model" % type)
		seen[Building.scene(type)] = type
		var walls = Building.profile(type)
		var half := Vector2(rules.buildings[type].width, rules.buildings[type].depth) * 0.8 * 0.5
		_check(walls == Building.SCENE_PROFILES.get(type) and walls is Dictionary
			and absf(walls.center_xz_m[0]) + walls.size_xz_m[0] * 0.5 <= half.x and absf(walls.center_xz_m[1]) + walls.size_xz_m[1] * 0.5 <= half.y,
			"art: %s's walls are its own model's, inside its footprint" % type)
		if model != null: model.free()
	_check(Building.scene("press") != Building.scene("dairy"), "art: the press and the dairy apart")
	_check(Building.scene("cottage") == "" and Building.scene("no_such") == "", "art: other types keep their art")
	_check(Building.scene_model("res://assets/dynamic_farm/processing/no_such.tscn") == null, "art: a missing file gives no scene")
	_check(Building.profile("cottage") == Building.KINDS.cottage.profile, "art: the cottage keeps its walls")
	var ids: Array = rules.processing.recipes.keys()
	for key: String in rules.processing.crafts:
		var item := Processing.craft_item(key, rules.processing.crafts[key])
		if not ids.has(item): ids.append(item)
	# SEN-C-780's rare makes (amber lamp, bell chime, pearl hairpin) have no item art yet: they keep their ICONS stand-in.
	var drawn := 0
	for id: String in ids:
		var t: Texture2D = ParcelItems.icon_of(id)
		var own := "res://assets/ui/v3/items/icon_item_%s.png" % id
		if ResourceLoader.exists(own):
			drawn += 1
			_check(t != null and t.resource_path == own and t.get_size() == Vector2(128, 128),
				"items: %s shows its own item art (%s)" % [id, t.resource_path if t != null else "none"])
		else:
			_check(t != null and ParcelItems.ICONS.has(id) and ParcelItems.own_art(id) == null and t.resource_path != own,
				"items: %s without its own art keeps its stand-in (%s)" % [id, t.resource_path if t != null else "none"])
		_check(KitchenCopy.item_icon(id) == t, "items: %s the same in the kitchen" % id)
	_check(drawn == 50, "items: SEN-C-832's 37 goods and 13 makes show their own art (%d of %d)" % [drawn, ids.size()])
	for recipe in ["lettuce_salad", "pea_soup", "beet_soup"]:
		var t: Texture2D = KitchenCopy.dish_icon(recipe)
		_check(t != null and t.resource_path == "res://assets/ui/v3/items/icon_item_dish_%s.png" % recipe and t.get_size() == Vector2(256, 256),
			"dishes: %s shows its own dish art" % recipe)
		_check(ParcelItems.icon_of("dish_%s" % recipe) == t and ParcelItems.icon_of("dish_%s@good" % recipe) == t
			and KitchenCopy.item_icon("dish_%s@good" % recipe) == t, "dishes: %s the same in the bag" % recipe)
	_check(ParcelItems.own_art("wood") == null and not ParcelItems.processed("crop_wheat") and ParcelItems.processed("fish_trap"),
		"items: only the processing's makes look for their own art")

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v

## SEN-C-831 (final plan R18): what the farm can make now (the board's goods requests draw from it, as server makeableGoods) and the
## input goods Sell All skips.
func _goods() -> void:
	var rules := ParcelFarm.rules()
	var xp := func(levels: Dictionary) -> Dictionary:
		var out := {}
		for id: String in levels: out[id] = 0 if int(levels[id]) <= 1 else int(rules.skills.list[id].xp[int(levels[id]) - 2])
		return {"xp": out, "firsts": []}
	var b := func(id: int, type: String) -> Dictionary:
		return {"id": id, "type": type, "model": type, "x": 2 * id, "y": 2, "width": 3, "depth": 3, "rotation": 0, "built_at": T0}
	_check(Processing.makeable_goods(rules, {"level": 4, "buildings": []}).is_empty(), "goods: no workshop, nothing")
	_check(Processing.makeable_goods(rules, {"level": 2, "buildings": [b.call(5, "mill")]}).is_empty(), "goods: Cooking opens at Lv3")
	_check(Processing.makeable_goods(rules, {"level": 3, "buildings": [b.call(5, "mill")]}) == ["wheat_flour"], "goods: a mill at Lv3 makes wheat flour")
	var mill := {"level": 3, "buildings": [b.call(5, "mill")], "skills": xp.call({"cooking": 4})}
	_check(Processing.makeable_goods(rules, mill) == ["wheat_flour", "potato_starch", "flour_sack"],
		"goods: Cooking 4, Farming 1: no corn flour or beet sugar yet (%s)" % [Processing.makeable_goods(rules, mill)])
	mill.skills = xp.call({"cooking": 4, "farming": 4})
	_check(Processing.makeable_goods(rules, mill) == ["wheat_flour", "corn_flour", "beet_sugar", "potato_starch", "flour_sack"], "goods: Farming 4 adds them")
	var oven := {"level": 5, "buildings": [b.call(6, "oven")], "skills": xp.call({"cooking": 4})}
	_check(Processing.makeable_goods(rules, oven) == ["hash_browns"], "goods: an oven alone makes hash browns")
	oven.buildings.append(b.call(5, "mill"))
	_check(Processing.makeable_goods(rules, oven) == ["wheat_flour", "potato_starch", "flour_sack", "hash_browns"], "goods: no bread without a coop")
	oven.buildings.append(b.call(2, "coop"))
	_check(Processing.makeable_goods(rules, oven).has("bread"), "goods: bread with a coop and a mill")
	_check(Processing.makeable_goods(rules, {"level": 3, "buildings": [], "other_buildings": ["mill"]}) == ["wheat_flour"], "goods: a mill on another plot counts")
	var top := {"level": 15, "buildings": [b.call(6, "oven"), b.call(5, "mill"), b.call(2, "coop")], "skills": xp.call({"cooking": 20, "farming": 20})}
	var made := Processing.makeable_goods(rules, top)
	_check(made.has("pumpkin_pie") and made.has("sweet_potato_pie") and not made.has("honey_cake") and not made.has("golden_pumpkin_pie")
		and not made.has("apple_pie"), "goods: no honey or golden pumpkin source, no apple tree: those pies never (%s)" % [made])
	var inputs := (rules.processing.recipes.keys() as Array).filter(func(id): return Processing.is_material(rules, id))
	_check(inputs == ["wheat_flour", "corn_flour", "beet_sugar", "yarn", "cotton_cloth"], "goods: the input goods Sell All skips (%s)" % [inputs])
	_check(not Processing.is_material(rules, "crop_wheat") and not Processing.is_material(rules, "bread"), "goods: a crop or a finished good is not one")
