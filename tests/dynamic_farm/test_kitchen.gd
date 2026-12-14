extends SceneTree
## The cottage kitchen (C-224, 0.4.7): the client copy of the rules against the server.
## - the shipped kitchen rules read, malformed ones are refused as the server refuses them;
## - every shared kitchen case (fixtures/kitchen_cases.json, also run by server/test/parcels/kitchen.test.ts): cooking takes the
##   ingredients, the server's replay judges the quality at collect, eating stops at the day's cap and 50 over Max, dishes sell;
## - every shared minigame plan and judgement (fixtures/cook_game_cases.json): the same plans from the same seeds and the same
##   results for the bots' inputs, all eighteen recipes (SEN-C-777: three more) with and without the spice rack;
## - a pot mid-cook and the day's meals survive the save's JSON and the local store, and collect the same after a reload.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_kitchen.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const CookGames = preload("res://modules/dynamic_farm/cook_games.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const T0 := 1795406400000
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	_rules()
	_cases()
	_games()
	_saves()
	await _games_live()
	_store()
	print("KITCHEN_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The shipped kitchen: fifteen recipes in three games (SEN-Q-360 table ⑤), SEN-C-777 three more (C-748 final §8), the owner's numbers
## (SEN-Q-342); malformed refused.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var k: Dictionary = rules.get("kitchen", {})
	_check(k.get("recipes", {}).size() == 18, "rules: eighteen recipes")
	var by := {"order": [], "heat": [], "chop": []}
	for id in k.recipes: by[Kitchen.game_of(k, k.recipes[id])].append(id)
	_check(by.order.size() == 8 and by.heat.size() == 6 and by.chop.size() == 4, "rules: 8 Add in Order, 6 Heat Control, 4 Chop Rhythm")
	_check(k.tiers["1"].energy == [20, 25, 30] and k.tiers["3"].energy == [70, 80, 90] and int(k.meals.daily_cap) == 100
		and int(k.meals.cabinet_cap) == 150 and int(k.meals.over_max) == 50, "rules: meals as the owner's table")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var edits := {
		"a group that is not there": func(r): r.kitchen.recipes.carrot_cake.items = {"@nope": 1},
		"an unknown game": func(r): r.kitchen.recipes.carrot_cake.game = "juggle",
		"a stage that is not there": func(r): r.kitchen.recipes.egg_pancake.stages = ["simmer"],
		"a step twice": func(r): r.kitchen.recipes.corn_cake.steps = ["water", "water"],
		"a bar of something not in the dish": func(r): r.kitchen.recipes.carrot_cake.bars = ["crop_potato"],
		"an unknown upgrade": func(r): r.kitchen.recipes.carrot_cake.unlock = "oven",
		"no pattern with that many notes": func(r): r.kitchen.games.chop.tiers["1"].notes = [7, 8],
		"a cabinet cap under the day's": func(r): r.kitchen.meals.cabinet_cap = 50,
		"a good line over the perfect one": func(r): r.kitchen.games.order.good_pct = 99,
	}
	for label in edits:
		var r: Dictionary = raw.duplicate(true)
		edits[label].call(r)
		_check(ParcelFarm.parse_rules(r).is_empty(), "rules: refused for %s" % label)
	var none: Dictionary = raw.duplicate(true)
	none.erase("kitchen")
	# C-237: the board's fish and dish requests name the kitchen's groups and tiers; without them too the rules still read.
	_check(ParcelFarm.parse_rules(none).is_empty(), "rules: without a kitchen the fish and dish requests are refused")
	none.requests.templates.erase("fresh_catch")
	none.requests.templates.erase("home_cooking")
	_check(not ParcelFarm.parse_rules(none).is_empty() and ParcelFarm.parse_rules(none).kitchen.is_empty(), "rules: without a kitchen they still read")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/kitchen_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 45, "kitchen cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "bag": r.state.bag, "energy": r.state.energy, "coins": r.state.coins, "kitchen": r.state.kitchen} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "kitchen case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "kitchen case '%s': the input save is untouched" % c.name)

func _games() -> void:
	var games: Dictionary = ParcelFarm.rules().kitchen.games
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/cook_game_cases.json"))
	_check(shared is Dictionary and shared.games.size() == 72, "game cases: 18 recipes × spice rack or not × 2 seeds")
	var same_plans := 0
	var same_results := 0
	var runs := 0
	for g: Dictionary in shared.games:
		var plan := CookGames.plan_game(games, g.kind, _ints(g.content), int(g.seed))
		if JSON.stringify(_ints(plan), "", true) == JSON.stringify(_ints(g.plan), "", true): same_plans += 1
		else: _check(false, "game %s rack=%s seed %d: plan %s, server %s" % [g.recipe, g.content.rack, int(g.seed), JSON.stringify(_ints(plan)), JSON.stringify(_ints(g.plan))])
		for r: Dictionary in g.runs:
			runs += 1
			var got := CookGames.judge(CookGames.ints(g.plan), CookGames.ints(r.inputs))
			if JSON.stringify(_ints(got), "", true) == JSON.stringify(_ints(r.result), "", true): same_results += 1
			else: _check(false, "game %s: judged %s, server %s" % [g.recipe, JSON.stringify(_ints(got)), JSON.stringify(_ints(r.result))])
	_check(same_plans == shared.games.size(), "game cases: every plan the server's (%d/%d)" % [same_plans, shared.games.size()])
	_check(same_results == runs, "game cases: every judgement the server's (%d/%d)" % [same_results, runs])

## The live rounds judge as the server: each kind played to a pattern, its Done! dots against the server's judge; Heat
## Control stopped early turns the pot Off and counts the rest as the judge will; past max_inputs nothing more is taken.
func _games_live() -> void:
	var games: Dictionary = ParcelFarm.rules().kitchen.games
	var now := [0]
	var clock := func() -> int: return now[0]
	# Heat, stopped a third of the way in on High.
	var heat_plan := CookGames.plan_game(games, "heat", {"tier": 1, "stages": ["sear", "grill"]}, 77)
	var heat: Control = load("res://scenes/dynamic_farm/cook_game_heat.gd").new(heat_plan)
	heat.clock = clock
	root.add_child(heat)
	heat.begin()
	heat.set_heat(3)
	now[0] = int(heat_plan.duration_ms) / 3
	heat._process(0.0)
	heat.stop()
	var judged := CookGames.judge(heat_plan, heat.inputs)
	_check(heat.inputs.back() == [now[0], 0], "heat stopped early: the pot goes Off where it stopped (%s)" % [heat.inputs])
	_check(heat.stage_scores() == judged.detail.stages, "heat stopped early: Done! per stage %s, the server %s" % [heat.stage_scores(), judged.detail.stages])
	heat.queue_free()
	# Chop: a tap on every note, then more than max_inputs taps are not all taken.
	var chop_plan := CookGames.plan_game(games, "chop", {"tier": 1, "bars": ["crop_carrot", "crop_carrot"]}, 78)
	var chop: Control = load("res://scenes/dynamic_farm/cook_game_chop.gd").new(chop_plan)
	chop.clock = clock
	now[0] = 0
	root.add_child(chop)
	chop.begin()
	for n in chop_plan.notes:
		now[0] = int(n)
		chop.chop()
	_check(CookGames.judge_chop(chop_plan, chop.inputs).tier == 2 and chop.results().all(func(g): return g == "perfect"),
		"chop on every note: Perfect, every bar's dot gold")
	for i in 200: chop.chop()
	_check(chop.inputs.size() == int(chop_plan.max_inputs), "chop: no more than max_inputs taps are taken (%d)" % chop.inputs.size())
	chop.queue_free()
	# Order: each step at its cue.
	var order_plan := CookGames.plan_game(games, "order", {"tier": 1, "steps": ["water", "crop_potato", "crop_cabbage"]}, 79)
	var order: Control = load("res://scenes/dynamic_farm/cook_game_order.gd").new(order_plan)
	order.clock = clock
	now[0] = 0
	root.add_child(order)
	order.begin()
	for i in (order_plan.steps as Array).size():
		now[0] = int(order_plan.cues[i])
		order.press(str(order_plan.steps[i]))
	order.press(str(order_plan.decoy))
	var r := CookGames.judge_order(order_plan, order.inputs)
	_check(order.results() == ["perfect", "perfect", "perfect"] and r.detail.grades == order.results() and int(r.detail.decoys) == 1,
		"order: on every cue the steps are Perfect as the judge grades them, the decoy counted (%s)" % [r])
	order.queue_free()
	await process_frame

## A pot mid-cook, its inputs and the day's meals read back as written; the reread save collects the same dish.
func _saves() -> void:
	var rules := ParcelFarm.rules()
	var farm := _home({"crop_carrot": 2, "dish_herbal_tea@good": 1}, 100)
	var r := ParcelFarm.apply(rules, farm, [{"type": "cook", "stove": 1, "recipe": "carrot_cake"}, {"type": "eat", "item": "dish_herbal_tea@good"}], T0)
	_check(r.ok and r.state.kitchen.pots.size() == 1 and int(r.state.energy.value) == 125, "saves: a cake on the stove, the tea eaten (+25)")
	var pot: Dictionary = r.state.kitchen.pots[0]
	var notes: Array = pot.game.notes
	var r2 := ParcelFarm.apply(rules, r.state, [{"type": "cook_inputs", "stove": 1, "inputs": notes.duplicate()}], int(pot.ready_at))
	var reread := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(r2.state)))
	_check(JSON.stringify(reread, "", true) == JSON.stringify(r2.state, "", true), "saves: the pot, its inputs and the day's meals read back as written")
	var a := ParcelFarm.apply(rules, r2.state, [{"type": "collect_dish", "stove": 1}], int(pot.ready_at))
	var b := ParcelFarm.apply(rules, reread, [{"type": "collect_dish", "stove": 1}], int(pot.ready_at))
	_check(a.ok and b.ok and a.state.bag == b.state.bag and a.state.bag.has("dish_carrot_cake@perfect"),
		"saves: every note chopped on the beat is Perfect, before and after the reload")
	var old := ParcelFarm.empty_state()
	old.erase("kitchen")
	_check(ParcelFarm.normalize(old).kitchen == Kitchen.empty_kitchen(), "saves: a save from before the kitchen reads as an empty one")

## The local store (the offline farm) cooks, saves, reloads and collects through the same rules.
func _store() -> void:
	var dir := "user://kitchen_test_%d" % Time.get_ticks_usec()
	var store := LocalStore.new("p-3512001", dir)
	var clock := [T0]
	store.now_ms = func() -> int: return clock[0]
	var entered: Dictionary = store.enter()
	_check(entered.get("ok", false), "store: entered")
	var v := int(entered.farm_version)
	var built: Dictionary = store.send(v, [{"type": "place_house", "x": 9, "y": 9}])
	_check(built.get("ok", false), "store: the cottage is built")
	var below: Dictionary = store.send(int(built.farm_version), [{"type": "cook", "stove": 1, "recipe": "herbal_tea"}])
	_check(not below.get("ok", true) and below.code == "CONDITION_NOT_MET", "store: below farm Lv3 no cooking yet (SEN-C-754)")
	# SEN-C-754 (R6): Cooking opens at farm Lv3; the local save goes there directly.
	var lv3 := ParcelFarm.normalize(built.farm)
	lv3.level = 3
	store._save(lv3, int(built.farm_version))
	var no_herbs: Dictionary = store.send(int(built.farm_version), [{"type": "cook", "stove": 1, "recipe": "herbal_tea"}])
	_check(not no_herbs.get("ok", true) and no_herbs.code == "NOT_ENOUGH", "store: no herbs, no tea (NOT_ENOUGH)")
	# Herbs straight into the local save, as gathering would.
	var save := ParcelFarm.normalize(built.farm)
	save.level = 3
	save.bag["wild_herb"] = 3
	store._save(save, int(built.farm_version))
	var cooked: Dictionary = store.send(int(built.farm_version), [{"type": "cook", "stove": 1, "recipe": "herbal_tea"}])
	_check(cooked.get("ok", false) and not cooked.farm.bag.has("wild_herb"), "store: Herbal Tea on the stove, the herbs taken")
	var again := LocalStore.new("p-3512001", dir)
	again.now_ms = store.now_ms
	var read: Dictionary = again.read()
	var pot: Dictionary = ParcelFarm.normalize(read.farm).kitchen.pots[0]
	clock[0] = int(pot.ready_at)
	var done: Dictionary = again.send(int(read.farm_version), [{"type": "collect_dish", "stove": 1}])
	_check(done.get("ok", false) and done.farm.bag.has("dish_herbal_tea"), "store: reloaded, collected with no inputs: a Normal tea")

## A welcomed farm with its cottage, this bag and Energy.
func _home(bag: Dictionary, energy: int) -> Dictionary:
	var rules := ParcelFarm.rules()
	var s := ParcelFarm.empty_state()
	s.welcomed_at = T0 - 3600000
	s.bag = {"blueprint_cottage": 1}
	var placed := ParcelFarm.apply(rules, s, [{"type": "place_building", "building": "cottage", "x": 10, "y": 10, "rotation": 0}], T0 - 3600000)
	var out: Dictionary = placed.state
	out.bag = bag.duplicate()
	out.energy = {"value": energy, "at": T0, "rested_on": null}
	out.level = 3   # SEN-C-754 (R6): Cooking opens at farm Lv3
	return out

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v) and absf(v) < 9.0e15: return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		var keys: Array = v.keys()
		keys.sort()
		for k in keys: out[k] = _ints(v[k])
		return out
	return v
