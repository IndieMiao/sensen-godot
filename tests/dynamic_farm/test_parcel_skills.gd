extends SceneTree
## SEN-C-754 (the dynamic farm's batch 1, C-748's final plan §3–5 and §11): the client copy of the skills
## (modules/dynamic_farm/parcel_skills.gd) against the server on the shared cases (fixtures/skill_cases.json, also run by
## server/test/parcels/skills.test.ts): each action trains its own skill, the one decay 1 ÷ (1 + (gap ÷ 2)²), ×3 below
## the next farm level's need, 10 more the first time, the opening order; the profile's skill cards (LOCK-22 review:
## Foraging from farm Lv5, Mining from Lv7, Smelting not yet; Pizza from the pizzeria's own level) and its `My parcels` row.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_skills.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")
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
	_decay()
	_cases()
	_actions()
	_cards()
	await _profile()
	print("PARCEL_SKILLS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _near(a: float, b: float) -> bool: return absf(a - b) < 0.001

func _farm(level: int, skills := {}) -> Dictionary:
	var s := ParcelFarm.empty_state()
	s.level = level
	if not skills.is_empty():
		var xp := {}
		for id: String in skills: xp[id] = 0.0 if int(skills[id]) <= 1 else float(ParcelFarm.rules().skills.list[id].xp[int(skills[id]) - 2])
		s.skills = {"xp": xp, "firsts": []}
	return s

## The shipped skills read; a malformed table refuses the whole rules, as the server refuses to start.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var k: Dictionary = rules.get("skills", {})
	_check(not k.is_empty() and k.list.keys() == Skills.SKILLS, "rules: the nine skills in order")
	_check(int(k.max_level) == 20 and int(k.list.mining.max_level) == 5 and int(k.list.foraging.shown) == 5 and int(k.list.mining.shown) == 7,
		"rules: 20 levels, Mining 5 until the mine, Foraging and Mining shown from 5 and 7")
	_check(not k.list.smelting.has("open") and int(k.list.cooking.open) == 3 and int(k.list.ranching.open) == 2, "rules: the opening order")
	_check(int(k.list.farming.xp[0]) == 72 and int(k.list.farming.xp[18]) == 28000, "rules: Farming's table")
	# SEN-C-825: Ranching's levels that open a batch of R15's (hens 7–10 at 10, cows 5–6 at 12, sheep 9–12 at 14) say so.
	var opens := func(level: int) -> Array: return Skills.opened(rules, "ranching", level, {})
	_check(opens.call(10).has("egg") and opens.call(12).has("milk") and opens.call(14).has("wool") and opens.call(15).size() == 3 and opens.call(11).is_empty(),
		"rules: Ranching 10 / 12 / 14 / 15 open the next batches: %s" % [[opens.call(10), opens.call(12), opens.call(14), opens.call(15), opens.call(11)]])
	_check(int(rules.energy.per_level) == 15 and ParcelFarm.max_energy(rules, _farm(15)) == 410, "rules: Max Energy 200 + 15 a level, 410 at Lv15")
	var lv3: Dictionary = ParcelFarm.next_level(rules, 2)
	_check(lv3.items == {"egg": 6, "@fish": 3} and lv3.skills == {"farming": 2, "ranching": 2} and int(lv3.coins) == 310,
		"rules: Lv3 asks 6 eggs, 3 of any fish, Farming 2, Ranching 2, 310 coins: " + str(lv3))
	var raw = JSON.parse_string(JSON.stringify(RulesSource.raw()))
	for bad: Callable in [func(r): r.skills.decay = 0, func(r): r.skills.list.erase("pizza"), func(r): r.skills.list.farming.xp[3] = 1,
			func(r): r.skills.farming["crop_turnip"] = 1, func(r): r.skills.gather.tree = ["baking", 1],
			func(r): r.farm_levels[0].skills = {"baking": 2}, func(r): r.farm_levels[0].items["@fishes"] = 1,
			# SEN-C-775 (R2): level gifts as the server reads them (skills.ts).
			func(r): r.skills.level_gifts = {"farming:1": {"egg": 1}}, func(r): r.skills.level_gifts = {"farming:3:x": {"egg": 1}},
			func(r): r.skills.level_gifts = {"farming:3": {}}, func(r): r.skills.level_gifts = {"baking:3": {"egg": 1}}]:
		var r = raw.duplicate(true)
		bad.call(r)
		_check(ParcelFarm.parse_rules(r).is_empty(), "rules: a malformed skills entry refuses the rules")
	var gifted = raw.duplicate(true)
	gifted.skills.level_gifts = {"farming:15": {"seed_artichoke": 3}}
	_check(not ParcelFarm.parse_rules(gifted).is_empty(), "rules: a well-formed level gift is taken")

func _decay() -> void:
	var rules := ParcelFarm.rules()
	var full := rules.duplicate(true)
	full.skills.farming = {}
	for crop: String in rules.crops: full.skills.farming[crop] = 1
	full.skills.farming.merge({"crop_carrot": 1, "crop_wheat": 2, "crop_potato": 3, "crop_cabbage": 4, "crop_corn": 5, "crop_pumpkin": 7,
		"crop_pineapple": 9, "crop_sweet_potato": 1, "crop_strawberry": 1, "crop_melon": 20}, true)
	for pair: Array in [[0, 1.0], [1, 0.8], [2, 0.5], [3, 1.0 / 3.25], [4, 0.2], [6, 0.1], [8, 1.0 / 17.0]]:
		var s := _farm(15, {"farming": 1 + int(pair[0])})
		_check(Skills.decay_gap(full, s, "farming", 1 + int(pair[0]), 1) == int(pair[0]) and _near(Skills.xp_for(full, s, "farming", 10, 1), 10.0 * float(pair[1])),
			"decay: gap %d earns %.3f of the base" % [pair[0], pair[1]])
	# SEN-C-775: every Farming level 1–12 has a crop now: at Farming 4 the newest is Lv4 (beet, tomato, soybean).
	_check(Skills.decay_gap(rules, _farm(15), "farming", 4, 1) == 3 and Skills.decay_gap(rules, _farm(15), "foraging", 12, 1) == 0,
		"decay: only up to the newest content there is")
	# R3 (V-2777; SEN-C-775): seeds sell by Farming level, so the farm level holds no crop back; a fruit tree waits for its farm level.
	_check(Skills.decay_gap(rules, _farm(4, {"farming": 8}), "farming", 8, 5) == 3
		and Skills.decay_gap(rules, _farm(12, {"farming": 13}), "farming", 13, 12) == 0
		and Skills.decay_gap(rules, _farm(13, {"farming": 13}), "farming", 13, 12) == 1,
		"decay: no farm level holds a crop back; the avocado tree waits for farm Lv13")
	# SEN-C-775: tackle sells by Fishing level: at 19 the salmon on a Carbon Rod with a Spinner is to be had; at 4 the Carbon Rod is not.
	_check(Skills.decay_gap(rules, _farm(1, {"fishing": 19}), "fishing", 19, 13) == 6
		and Skills.decay_gap(rules, _farm(15, {"fishing": 4}), "fishing", 6, 1) == 2,
		"decay: fish needing tackle not sold yet do not count")
	# SEN-C-777: a Lv2 farm has no processing building's blueprint yet, so its cooking is the kitchen's tiers alone.
	_check(Skills.decay_gap(rules, _farm(2, {"ranching": 6}), "ranching", 6, 3) == 0 and Skills.decay_gap(rules, _farm(2), "cooking", 12, 3) == 0,
		"decay: the sheep pen before its level, tier 3 dishes before the kitchen wing do not count")
	# SEN-C-777 (R3): processing recipes count once their building stands or its blueprint's level is reached (server skills.test.ts).
	_check(Skills.decay_gap(rules, _farm(15), "cooking", 12, 3) == 9 and Skills.decay_gap(rules, _farm(3), "cooking", 6, 1) == 5
		and Skills.decay_gap(rules, _farm(4), "crafting", 5, 1) == 1, "decay: the mill's, oven's and workbench's recipes are content")
	# SEN-C-853 (R3): a recipe needing a rare material with no source now (amber, the lucky bell: no Lv8 Foraging or Ranching content;
	# pearls below Fishing 5's Carbon Rod) does not count; it counts again once the material has a source (server skills.test.ts).
	var lv4 := _farm(4, {"crafting": 13})
	_check(Skills.decay_gap(rules, lv4, "crafting", 9, 1) == 1 and Skills.decay_gap(rules, lv4, "crafting", 13, 1) == 9
		and Skills.decay_gap(rules, _farm(4, {"crafting": 13, "fishing": 9}), "crafting", 13, 1) == 10,
		"decay: the amber lamp, bell chime and pearl hairpin count only once their rare material has a source")
	var amber: Dictionary = rules.duplicate(true)
	amber.skills.gather.flower = ["foraging", 8]
	var plain: Dictionary = rules.duplicate(true)
	plain.erase("rare")
	_check(Skills.decay_gap(amber, lv4, "crafting", 9, 1) == 8 and Skills.decay_gap(plain, lv4, "crafting", 13, 1) == 10
		and _near(Skills.xp_for(rules, lv4, "crafting", 10, 1), 10.0 / (1.0 + 4.5 * 4.5)),
		"decay: amber with a Lv8 source counts again; without rare rules nothing is held back")
	_check(_near(Skills.xp_for(rules, _farm(2, {"farming": 1}), "farming", 3, 1), 9.0) and _near(Skills.xp_for(rules, _farm(4, {"farming": 4}), "farming", 3, 1), 3.0 / 3.25),
		"decay: stuck below the next level's need ×3, at the need decayed again")

## The same skill cases as the server (fixtures/skill_cases.json): both sides must give the file's results.
func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/skill_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 15, "skill cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now), shared.parcel_id)
		var got := {"ok": true, "level": r.state.level, "skills": r.state.get("skills"), "bag": r.state.bag} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "skill case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])

## Fishing and Cooking (run on the server by skills.test.ts directly): a landed fish 8, a dish 10, the first 12 a day.
func _actions() -> void:
	var rules := ParcelFarm.rules()
	var s := _farm(15)
	Skills.on_landed(rules, s, "fish_crucian")
	_check(_near(Skills.xp_of(s, "fishing"), 8.0), "actions: a landed fish is 8 Fishing")
	for i in 13: Skills.on_dish(rules, s, "carrot_cake" if i == 0 else "grilled_fish", 1, "2026-12-13")
	var c := Skills.skills_of(s.skills)
	_check(int(c.cooked_today) == 13 and c.firsts == ["cook:carrot_cake", "cook:grilled_fish"], "actions: dishes counted, firsts kept")
	var total := Skills.xp_of(s, "cooking")
	Skills.on_dish(rules, s, "grilled_fish", 1, "2026-12-13")
	_check(_near(Skills.xp_of(s, "cooking"), total), "actions: past 12 a day a dish gives none")
	Skills.on_dish(rules, s, "grilled_fish", 1, "2026-12-14")
	_check(Skills.xp_of(s, "cooking") > total, "actions: a new player day counts again")
	_check(Skills.open_refusal(rules, _farm(2), "cooking") == {"code": "CONDITION_NOT_MET", "detail": {"level": 2, "min_level": 3, "skill": "cooking"}}
		and Skills.open_refusal(rules, _farm(3), "cooking").code == "", "actions: Cooking opens at farm Lv3")

## The profile's cards: shown by the farm's level, unopened ones marked, Pizza from the pizzeria's save.
func _cards() -> void:
	var rules := ParcelFarm.rules()
	var keys := func(level: int) -> Array: return Skills.cards(rules, RulesSource.raw(), _farm(level)).map(func(x): return x.key)
	_check(keys.call(1) == ["farming", "ranching", "fishing", "cooking", "pizza", "crafting"], "cards: Lv1, no Foraging, Mining or Smelting: " + str(keys.call(1)))
	_check(keys.call(5) == ["farming", "ranching", "foraging", "fishing", "cooking", "pizza", "crafting"], "cards: Foraging from Lv5")
	_check(keys.call(7).size() == 8 and keys.call(7).has("mining") and not keys.call(15).has("smelting"), "cards: Mining from Lv7, no Smelting yet")
	var one: Array = Skills.cards(rules, RulesSource.raw(), _farm(1, {"farming": 3}))
	_check(one[0].level == 3 and one[0].progress == 0.0 and one[0].open and not one[3].open and one[3].open_level == 3,
		"cards: Farming Lv3 at its threshold, Cooking not open until Lv3: " + str(one[3]))
	var half := _farm(1)
	half.skills = {"xp": {"farming": 36.0}, "firsts": []}
	_check(_near(float(Skills.cards(rules, RulesSource.raw(), half)[0].progress), 0.5), "cards: the ring is the way to the next level")
	var pizza := _farm(1)
	pizza.pizza = {"level": 4, "xp": 60.0}
	var p: Dictionary = Skills.cards(rules, RulesSource.raw(), pizza)[4]
	_check(p.key == "pizza" and p.level == 4, "cards: Pizza's level is the pizzeria's own: " + str(p))

## The profile page draws the cards and the `My parcels` row; a tap on the row asks for the farm.
func _profile() -> void:
	var view := {"profile": {"name": "Ada"}, "home": {"name": "Ada's farm"}, "skills": Skills.cards(ParcelFarm.rules(), RulesSource.raw(), _farm(5)),
		"parcels": {"count": 1}}
	var Page = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	var page = Page.new(view)
	root.add_child(page)
	await process_frame
	var cards: Array = page.find_children("Skill_*", "", true, false)
	_check(cards.size() == 7, "profile: seven skill cards at Lv5: %d" % cards.size())
	var row = page.find_child("ParcelsRow", true, false)
	_check(row != null and row.visible, "profile: the My parcels row")
	var asked := [0]
	page.farm_pressed.connect(func(): asked[0] += 1)
	if row != null: row.pressed.emit()
	_check(asked[0] == 1, "profile: the row asks for the farm")
	var cooking: Control = page.find_child("Skill_cooking", true, false)
	_check(cooking != null and is_equal_approx(cooking.modulate.a, 1.0), "profile: an open skill is drawn in full")
	var locked = Page.new({"profile": {"name": "Bo"}, "skills": Skills.cards(ParcelFarm.rules(), RulesSource.raw(), _farm(1))})
	root.add_child(locked)
	await process_frame
	var dim: Control = locked.find_child("Skill_cooking", true, false)
	_check(dim != null and dim.modulate.a < 1.0, "profile: Cooking before farm Lv3 is dimmed")
	_check(locked.find_child("ParcelsRow", true, false) == null or not locked.find_child("ParcelsRow", true, false).visible,
		"profile: no parcels block, no row")
	page.queue_free()
	locked.queue_free()
	await process_frame

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
