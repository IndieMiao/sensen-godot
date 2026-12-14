extends SceneTree
## C-191: the Request Board at the Washington Square Travel Post. The client copy of the rules against the server on
## the shared cases (fixtures/request_cases.json, also run by server/test/parcels/requests.test.ts) and the hash's
## reference values; the local stand-in answers reads with the board settled; the drawer (parcel_board.gd through
## parcel_town.gd): Track, Deliver (the coins, the bag, the slot refilled at once), the gaps on the key, the request
## sheet, Drop request and Dropped, the day's cap.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_parcel_board.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
## Loaded at run time: these use autoloads (Avatar, Localization), which a preload here would compile before.
var Town: GDScript
var Board: GDScript
const T0 := 1795406400000
const H := 3600000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_board_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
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
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	Board = load("res://scenes/dynamic_farm/parcel_board.gd")
	_clean()
	_rules()
	_hash()
	_cases()
	_saves()
	_store()
	_model()
	await _loading()
	await _drawer()
	await _turned(true)
	await _turned(false)
	await _drop()
	await _combo()
	await _daily_order()
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_BOARD checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

## The shipped requests as the server reads them; malformed ones are refused as the server refuses them.
func _rules() -> void:
	var q: Dictionary = ParcelFarm.rules().requests
	_check(q.slots == 2 and q.done_refill_seconds == 0 and q.drop_refill_seconds == 8 * 3600 and q.expire_seconds == 72 * 3600
		and q.daily_max == 6 and q.daily_bonus_max == 100 and q.floor_percent == 100, "rules: 2 slots, at once / 8 h / 72 h, 6 a day, 100, Jasmine's price")
	# C-197 (SEN-Q-281): count and bonus by item, Lv3 and below / Lv4 on.
	var band := func(low: Array, high: Array, bonus: int) -> Array:
		return [{"level": 1, "qty": low, "bonus": bonus}, {"level": 4, "qty": high, "bonus": bonus}]
	_check(q.item_tiers == {"crop_carrot": band.call([3, 5], [5, 8], 10), "wood": band.call([4, 6], [6, 10], 10), "stone": band.call([4, 6], [6, 10], 10),
		"egg": band.call([2, 3], [3, 5], 20), "milk": band.call([1, 2], [2, 3], 20), "wool": band.call([1, 2], [2, 3], 20)},
		"rules: SEN-Q-281's counts and bonuses by item (%s)" % [q.item_tiers])
	_check(q.tiers == band.call([3, 5], [5, 8], 10), "rules: the shared tiers (for an item with none of its own)")
	_check(q.templates.keys() == ["fresh_greens", "timber_run", "stone_order", "egg_basket", "fresh_milk", "wool_bundle", "fresh_catch", "home_cooking",
			"workshop_goods"]
		and q.templates.egg_basket == {"item": "egg", "building": "coop"} and q.templates.fresh_milk == {"item": "milk", "building": "barn"}
		and q.templates.wool_bundle == {"item": "wool", "building": "sheep_pen"},
		"rules: carrots, timber, stone, eggs with a coop, milk with a barn (C-192), wool with a sheep pen (C-182), fish and dishes (C-237), goods (SEN-C-831), in the file's order")
	# SEN-C-831 (final plan R18, SEN-Q-1349 A): any good the farm can make now, 1–2 / 2–3 from Lv8, +20.
	_check(q.templates.workshop_goods == {"goods": true, "tiers": [{"level": 1, "qty": [1, 2], "bonus": 20}, {"level": 8, "qty": [2, 3], "bonus": 20}]},
		"rules: the goods request (%s)" % [q.templates.workshop_goods])
	# C-237 (SEN-C-223 §7, SEN-Q-342): any common fish 2–3 / 3–5 for +10, any tier-1 dish 1–2 / 2–3 for +20; 5 landed (cooked) and one in 3 days.
	_check(q.templates.fresh_catch == {"group": "common_fish", "habit": {"of": "fishing", "min": 5, "recent_seconds": 72 * 3600},
		"tiers": band.call([2, 3], [3, 5], 10)} and q.templates.home_cooking == {"dish_tier": 1,
		"habit": {"of": "cooking", "min": 5, "recent_seconds": 72 * 3600}, "tiers": band.call([1, 2], [2, 3], 20)},
		"rules: the fish and dish requests (%s, %s)" % [q.templates.fresh_catch, q.templates.home_cooking])
	# C-696 (owner SEN-Q-1096 / Q-281 / Q-1104 / Q-1107): from Lv4, 20% of new requests, one a day, 2–8 kinds, +40; Q-281's
	# six the lower half of their Lv4 band, fish and dishes their template's Lv4 tier.
	_check(q.combo == {"template": "combo_order", "min_level": 4, "chance_percent": 20, "daily_max": 1, "min_kinds": 2, "max_kinds": 8,
		"bonus": 40, "qty": {"fresh_greens": [5, 6], "timber_run": [6, 8], "stone_order": [6, 8], "egg_basket": [3, 4], "fresh_milk": [2, 2],
		"wool_bundle": [2, 2], "workshop_goods": [1, 2]}}, "rules: the combo order (%s)" % [q.combo])
	var rules := ParcelFarm.rules()
	_check(["crop_carrot", "wood", "stone", "egg", "milk", "wool"].map(func(i): return ParcelFarm.floor_price(rules, i)) == [12, 2, 2, 20, 45, 30],
		"prices 12 / 2 / 2 / 20 / 45 / 30, Jasmine's own")
	for pair in [["fresh_greens", "crop_carrot"], ["timber_run", "wood"], ["stone_order", "stone"], ["egg_basket", "egg"], ["fresh_milk", "milk"],
			["wool_bundle", "wool"]]:
		for level in [1, 3, 4, 7]:
			_check(ParcelFarm.tier_for(rules, level, pair[0]) == q.item_tiers[pair[1]][0 if level < 4 else 1], "rules: %s at Lv%d by its item" % [pair[0], level])
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(change: Callable) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		change.call(copy.requests)
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call(func(_q): pass), "rules: the shipped requests parse")
	_check(bad.call(func(r): r.slots = 0), "rules: no slots refused")
	_check(bad.call(func(r): r.expire_seconds = 60), "rules: a swap under an hour refused")
	_check(bad.call(func(r): r.tiers = [{"level": 2, "qty": [2, 3], "bonus": 10}]), "rules: tiers not from Lv1 refused")
	_check(bad.call(func(r): r.tiers = [{"level": 1, "qty": [3, 2], "bonus": 10}]), "rules: a count range upside down refused")
	_check(bad.call(func(r): r.templates = {"x": {"item": "seed_carrot"}}), "rules: an item Jasmine does not buy refused")
	_check(bad.call(func(r): r.templates = {"x": {"item": "egg", "building": "pen"}}), "rules: an unknown building refused")
	_check(bad.call(func(r): r.templates.egg_basket.tiers = [{"level": 2, "qty": [1, 2], "bonus": 20}]), "rules: a template's own tiers from Lv1 too")
	_check(bad.call(func(r): r.item_tiers = []), "rules: item tiers not a map refused")
	_check(bad.call(func(r): r.item_tiers.egg = [{"level": 1, "qty": [3, 2], "bonus": 20}]), "rules: an item's count range upside down refused")
	_check(not bad.call(func(r): r.erase("item_tiers")), "rules: no item tiers is fine (the shared ones)")
	_check(bad.call(func(r): r.templates["x"] = {"group": "rare_fish"}), "rules: a group the kitchen does not have refused")
	_check(bad.call(func(r): r.templates["x"] = {"dish_tier": 7}), "rules: a dish tier with no dishes refused")
	_check(bad.call(func(r): r.templates["x"] = {"item": "egg", "group": "common_fish"}), "rules: an item and a group both refused")
	_check(bad.call(func(r): r.templates["x"] = {"group": "common_fish", "habit": {"of": "hunting", "min": 5, "recent_seconds": 3600}}),
		"rules: an unknown habit refused")
	_check(not bad.call(func(r): r.templates["x"] = {"group": "vegetable"}), "rules: any vegetable is a group too")
	_check(bad.call(func(r): r.templates.workshop_goods.goods = 1), "rules: goods other than `true` refused (SEN-C-831)")
	_check(bad.call(func(r): r.templates.workshop_goods.item = "egg"), "rules: goods and an item both refused")
	# C-696: the combo order's bounds, as the server's parseCombo.
	_check(not bad.call(func(r): r.erase("combo")), "rules: no combo orders is fine")
	_check(bad.call(func(r): r.combo.template = "fresh_greens"), "rules: a combo named as a template refused")
	_check(bad.call(func(r): r.combo.min_kinds = 1), "rules: a combo of one kind refused")
	_check(bad.call(func(r): r.combo.max_kinds = 9), "rules: a combo of more than 8 kinds refused")
	_check(bad.call(func(r): r.combo.merge({"min_kinds": 5, "max_kinds": 4}, true)), "rules: combo kinds upside down refused")
	_check(bad.call(func(r): r.combo.chance_percent = 101), "rules: a combo chance over 100% refused")
	_check(bad.call(func(r): r.combo.daily_max = 0), "rules: no combos a day refused (leave combo out instead)")
	_check(bad.call(func(r): r.combo.qty = {"nothing": [1, 2]}), "rules: combo counts for an unknown template refused")
	_check(bad.call(func(r): r.combo.qty.fresh_greens = [3, 2]), "rules: combo counts upside down refused")
	var no_kitchen: Dictionary = raw.duplicate(true)
	no_kitchen.erase("kitchen")
	_check(ParcelFarm.parse_rules(no_kitchen).is_empty(), "rules: fish and dish requests need the kitchen's groups and tiers")
	# A milk template (C-192's line) takes milk's tiers with no other change.
	var milk: Dictionary = raw.duplicate(true)
	milk.economy.sell_prices["milk"] = 45
	milk.requests.templates = {"fresh_milk": {"item": "milk"}}
	milk.requests.erase("combo")   # its counts name the templates replaced here (C-696)
	milk.requests.erase("daily_order")   # so do the daily order's raw kinds (SEN-C-844)
	var milk_rules := ParcelFarm.parse_rules(milk)
	_check(ParcelFarm.tier_for(milk_rules, 3, "fresh_milk") == {"level": 1, "qty": [1, 2], "bonus": 20}
		and ParcelFarm.tier_for(milk_rules, 4, "fresh_milk") == {"level": 4, "qty": [2, 3], "bonus": 20}, "rules: milk 1–2 / 2–3 for +20 by its item")
	var own: Dictionary = raw.duplicate(true)
	own.requests.templates.egg_basket.tiers = [{"level": 1, "qty": [1, 1], "bonus": 20}, {"level": 4, "qty": [3, 3], "bonus": 25}]
	var own_rules := ParcelFarm.parse_rules(own)
	_check(ParcelFarm.tier_for(own_rules, 1, "egg_basket") == {"level": 1, "qty": [1, 1], "bonus": 20}
		and ParcelFarm.tier_for(own_rules, 5, "egg_basket") == {"level": 4, "qty": [3, 3], "bonus": 25}
		and ParcelFarm.tier_for(own_rules, 5, "fresh_greens") == own_rules.requests.item_tiers.crop_carrot[1], "rules: a template's own tiers, the others their item's")
	var none: Dictionary = raw.duplicate(true)
	none.erase("requests")
	var parsed := ParcelFarm.parse_rules(none)
	_check(not parsed.is_empty() and parsed.requests.is_empty(), "rules: without requests, no board")
	var s := ParcelFarm.view(parsed, ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {},
		"welcomed_at": T0}), T0)
	_check(s.board.slots.is_empty(), "rules: without requests the board stays empty")

## The same four values as server/test/parcels/requests.test.ts.
func _hash() -> void:
	var got := ["", "a", "abc", "1795406400000:0:1795406400000:1:t"].map(ParcelFarm.hash32)
	_check(got == [2872998923, 444641715, 482950588, 3549447585], "hash32 matches the server's (%s)" % [got])

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/request_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 12, "request cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var got := {}
		if not c.has("commands") or c.commands == null:
			var v := ParcelFarm.view(rules, farm, int(c.now))
			got = {"ok": true, "board": v.board, "bag": v.bag, "coins": v.coins, "requests_done": v.requests_done}
		else:
			var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
			got = {"ok": true, "board": r.state.board, "bag": r.state.bag, "coins": r.state.coins, "requests_done": r.state.requests_done} \
				if r.ok else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "request case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "request case '%s': the input save is untouched" % c.name)

## The board and the count survive the save's JSON; a save from before C-191 reads with an empty board and 0.
func _saves() -> void:
	var rules := ParcelFarm.rules()
	var s := ParcelFarm.view(rules, _welcomed(), T0)
	var reread := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(s)))
	_check(JSON.stringify(reread, "", true) == JSON.stringify(s, "", true), "saves: the board reads back as written")
	var old := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0})
	_check(old.board == ParcelFarm.empty_board() and old.requests_done == 0, "saves: before C-191 an empty board, 0 done")
	var odd: Dictionary = JSON.parse_string(JSON.stringify(s))
	odd.board.slots.append({"req": {"id": "x"}, "refill_at": T0})
	odd.board.slots.append({"refill_at": T0})
	odd.board.seq = 0
	odd.requests_done = -2
	var cleaned := ParcelFarm.normalize(odd)
	_check(cleaned.board.slots.size() == 2 and cleaned.board.seq == 2 and cleaned.requests_done == 0,
		"saves: malformed slots left out, the id counter never below the board's")

## The local stand-in reads out the board settled to now, as the server's read does.
func _store() -> void:
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(_welcomed(), 1)
	var read: Dictionary = store.read()
	_check(read.farm.board.slots.size() == 2 and read.farm.board.slots.all(func(sl): return sl.req != null), "store: a read shows both requests")
	var sent: Dictionary = store.send(1, [{"type": "accept_request", "request": 1}])
	_check(sent.ok and sent.farm.board.slots[0].req.status == "accepted" and sent.farm.board.slots[0].req.id == read.farm.board.slots[0].req.id,
		"store: the request the read showed is the one the command finds")
	_clean()

## The list's rows as P0's Stall Board draws them: Track while open and short, Deliver when ready; C-696 (SEN-Q-1108): a
## key that cannot go now is a grey Deliver with no gap written, and no count line (the counts are on the tiles).
func _model() -> void:
	var rules := ParcelFarm.rules()
	var s := _board_farm({"crop_carrot": 3})
	var m: Dictionary = Board.model(rules, s, T0 + H)
	_check(m.facts == [["Requests today", "0/6"]], "model: `Requests today 0/6` (%s)" % [m.facts])
	var carrot: Dictionary = m.cards[0]
	_check(carrot.title == "Fresh Greens" and carrot.status == "Ready to deliver" and carrot.facts == []
		and carrot.reward == "46 coins" and carrot.command == "Deliver" and carrot.reason == ""
		and carrot.cmd == {"type": "deliver_request", "request": 1}, "model: 3 carrots in the bag, ready: Deliver · 46 coins (3 × 12 + 10) (%s)" % [carrot])
	var eggs: Dictionary = m.cards[1]
	_check(eggs.title == "Egg Basket" and eggs.status == "Tracked" and eggs.command == "Deliver" and eggs.reason == "Deliver"
		and eggs.cmd.is_empty() and eggs.reward == "60 coins" and eggs.needs[0].have == 0 and eggs.needs[0].need == 2,
		"model: tracked eggs, none in the bag: a grey Deliver, no gap on the key; the tile shows 0/2 (%s)" % [eggs])
	# C-192: milk with a barn, drawn and named as the eggs: `Fresh Milk`, `2 Milk` (milk does not take an s).
	var milk_farm := _board_farm({"milk": 1})
	milk_farm.buildings.append({"id": 3, "type": "barn", "model": "cow_barn", "x": 20, "y": 10, "width": 8, "depth": 6, "rotation": 0,
		"built_at": T0, "animals": ["cow", "cow"]})
	_check(ParcelFarm.eligible_templates(rules, milk_farm, T0).has("fresh_milk") and not ParcelFarm.eligible_templates(rules, _board_farm({}), T0).has("fresh_milk"),
		"rules: milk is drawn only with a barn")
	milk_farm.board.slots[1].req = {"id": 2, "template": "fresh_milk", "item": "milk", "qty": 3, "bonus": 10, "drawn_at": T0, "status": "accepted"}
	var milk: Dictionary = Board.model(rules, milk_farm, T0 + H).cards[1]
	_check(milk.title == "Fresh Milk" and milk.facts == [] and milk.reason == "Deliver" and milk.needs[0].name == "Milk" and Board.noun_of("milk") == "milk",
		"model: a tracked milk request (%s)" % [milk])
	var open := _board_farm({})
	open.board.slots[1].req.status = "open"
	var o: Dictionary = Board.model(rules, open, T0 + H).cards[1]
	_check(o.status == "Open" and o.command == "Track" and o.cmd == {"type": "accept_request", "request": 2}, "model: open and short: Track")
	var capped := _board_farm({"crop_carrot": 3})
	capped.board.merge({"day": ParcelFarm.day_key(rules, T0 + H), "done_today": 6, "bonus_today": 95}, true)
	var c: Dictionary = Board.model(rules, capped, T0 + H)
	_check(c.facts == [["Requests today", "6/6"], ["Bonus today", "95/100"]] and c.cards[0].reason == "Deliver" and c.cards[0].cmd.is_empty(),
		"model: at the day's cap a ready key is a grey Deliver; the page says `Requests today 6/6` (%s)" % [c.cards[0]])
	_check(c.cards[0].reward.begins_with("41 coins · Bonus resets in "), "model: 5 of the bonus left pays 36 + 5 and says when it resets (%s)" % c.cards[0].reward)
	var waiting := _board_farm({})
	waiting.board.slots[1] = {"req": null, "refill_at": T0 + 9 * H}
	var w: Dictionary = Board.model(rules, waiting, T0 + H)
	_check(w.facts == [["Requests today", "0/6"], ["Next request", "8h"]] and w.cards.size() == 1 and w.due == T0 + 9 * H,
		"model: a dropped slot says `Next request 8h` (%s)" % [w.facts])
	# C-237: a fish request counts any common fish; its pay is what delivering now hands in, each at its own price, and the
	# cheapest for the one short (3 + 4 + 3 + 10).
	var fish := _board_farm({"fish_crucian": 1, "fish_mullet": 1, "fish_perch": 2})
	fish.board.slots[0].req = {"id": 1, "template": "fresh_catch", "item": "@common_fish", "qty": 3, "bonus": 10, "drawn_at": T0, "status": "accepted"}
	var f: Dictionary = Board.model(rules, fish, T0 + H).cards[0]
	_check(f.title == "Fresh Catch" and f.facts == [] and f.reason == "Deliver" and f.needs[0].have == 2
		and f.needs[0].name == "Common Fish" and f.needs[0].icon != null and f.reward == "20 coins" and Board.noun_of("@common_fish") == "common fish",
		"model: a tracked fish request with 2 common fish (the perch does not count) (%s)" % [f])
	# A dish request: any tier-1 dish, the Normal tea before the Perfect cake (3 + 30 + 20); the custard roll is tier 2.
	var dish := _board_farm({"dish_herbal_tea": 1, "dish_carrot_cake@perfect": 1, "dish_custard_roll": 2})
	dish.board.slots[1].req = {"id": 2, "template": "home_cooking", "item": "@dish_tier_1", "qty": 2, "bonus": 20, "drawn_at": T0, "status": "open"}
	var d: Dictionary = Board.model(rules, dish, T0 + H).cards[1]
	_check(d.title == "Home Cooking" and d.facts == [] and d.status == "Ready to deliver" and d.reward == "53 coins"
		and d.cmd == {"type": "deliver_request", "request": 2} and d.needs[0].have == 2, "model: a dish request, ready (%s)" % [d])
	var paid := ParcelFarm.apply(rules, dish, [{"type": "deliver_request", "request": 2}], T0 + H)
	_check(paid.ok and int(paid.state.coins) == 53 and paid.state.bag.get("dish_herbal_tea", 0) == 0 and paid.state.bag.get("dish_carrot_cake@perfect", 0) == 0
		and paid.state.bag.dish_custard_roll == 2, "deliver: the two tier-1 dishes go for 53, the tier-2 rolls stay (%s)" % [paid.get("state", {}).get("bag")])
	# Drawn only for a farm that fishes (cooks): 5 landed and one within 3 days of the draw.
	var keen := _welcomed()
	keen.fishing = {"cast": null, "casts": 9, "caught": {"fish_carp": 5}, "landed_at": T0, "gifted_at": T0, "bought": {"day": null, "counts": {}}, "last": null}
	keen.kitchen.cooked = 5
	keen.kitchen.cooked_at = T0
	_check(ParcelFarm.eligible_templates(rules, keen, T0 + 71 * H).has("fresh_catch") and ParcelFarm.eligible_templates(rules, keen, T0 + 71 * H).has("home_cooking")
		and not ParcelFarm.eligible_templates(rules, keen, T0 + 72 * H).has("fresh_catch") and not ParcelFarm.eligible_templates(rules, keen, T0 + 72 * H).has("home_cooking")
		and not ParcelFarm.eligible_templates(rules, _welcomed(), T0).has("fresh_catch") and not ParcelFarm.eligible_templates(rules, _welcomed(), T0).has("home_cooking"),
		"rules: fish and dish requests only within 3 days of the last catch / dish, never for a farm that never fished or cooked")
	# SEN-C-831: goods requests only for a farm that can make one; the row is named after the good and pays its price.
	var mill := _board_farm({"wheat_flour": 1})
	mill.level = 3
	_check(not ParcelFarm.eligible_templates(rules, mill, T0).has("workshop_goods"), "rules: no goods request without a workshop")
	mill.buildings.append({"id": 5, "type": "mill", "model": "mill", "x": 30, "y": 20, "width": 3, "depth": 3, "rotation": 0, "built_at": T0})
	_check(ParcelFarm.eligible_templates(rules, mill, T0).has("workshop_goods"), "rules: a mill at Lv3 can make wheat flour, so goods requests come")
	mill.board.slots[1].req = {"id": 2, "template": "workshop_goods", "item": "wheat_flour", "qty": 2, "bonus": 20, "drawn_at": T0, "status": "accepted"}
	var g: Dictionary = Board.model(rules, mill, T0 + H).cards[1]
	_check(g.title == "Wheat Flour" and g.needs[0].name == "Wheat Flour" and g.needs[0].have == 1 and g.needs[0].need == 2 and g.reward == "44 coins"
		and g.reason == "Deliver" and Board.noun_of("wheat_flour") == "wheat flour", "model: a tracked goods request, 1 of 2 wheat flour, 2 × 12 + 20 (%s)" % [g])

## A local store whose read waits until `release` is emitted (a phone's first read took 4–9 s, V-861).
class SlowStore extends RefCounted:
	signal release
	var inner: RefCounted
	func _init(inner_: RefCounted) -> void: inner = inner_
	func read() -> Dictionary:
		await release
		return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary: return inner.send(base_version, commands)

## C-264: while the save is still being read the drawer says `Loading requests…` (no bare `…`, no Coins 0); once it is
## read the list replaces it.
func _loading() -> void:
	UiMotion.reduced = true
	_clean()
	var local := LocalStore.new(PARCEL, DIR)
	local.now_ms = func() -> int: return T0 + H
	local._save(_board_farm({"crop_carrot": 3}), 4)
	var store := SlowStore.new(local)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	for i in 3: await process_frame
	var board = town.board
	var lines: Array = board.page_box.get_children().filter(func(n: Node): return n is Label).map(func(l: Label): return l.text)
	_check(town.busy and board != null and lines == ["Loading requests…"] and board.cards.is_empty(),
		"C-264: the board opens at once saying `Loading requests…` while the save is read (%s)" % [lines])
	_check(not board.coins.visible, "C-264: no Coins row (0) before the save is read")
	store.release.emit()
	await _settle(town)
	_check(not town.busy and board.cards.size() == 2 and board.coins.visible and board.coins.value == "0"
		and board.page_box.get_children().filter(func(n: Node): return n is Label and n.text == "Loading requests…").is_empty(),
		"C-264: the read lands: the list replaces the loading line, the Coins row shows")
	town.close()
	host.queue_free()
	await process_frame
	_clean()

## The board opened from the room: the drawer, Track, Deliver (coins float, the slot refilled), the sheet.
## C-186 (C-185 §3.6): a Coins row under the title, raised rows with status tags, Deliver primary / Track secondary; a
## delivery's float is the v3 one. Reduced motion here (the Done row's hold and fold are timed animations).
func _drawer() -> void:
	UiMotion.reduced = true
	var store := LocalStore.new(PARCEL, DIR)
	var clock := [T0 + H]
	store.now_ms = func() -> int: return clock[0]
	store._save(_board_farm({"crop_carrot": 3}), 4)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	await _settle(town)
	var board = town.board
	_check(board != null and town.card == null and board.title.text == "Request Board", "the board opens straight away, no greeting")
	_check(board.cards.size() == 2 and board.cards.has(1) and board.cards.has(2), "both requests are listed")
	var key: UiCommandButton = board.cards[1].command_button()
	_check(key.label == "Deliver" and key.reason == "", "the carrot row's key is Deliver")
	var egg_key: UiCommandButton = board.cards[2].command_button()
	_check(egg_key.is_unavailable() and egg_key.text == "Deliver" and not egg_key.text.contains("Need"),
		"C-696 (SEN-Q-1108): the egg row's key is a grey Deliver, no gap written (%s)" % egg_key.text)
	_check(board.coins.value == "0" and board.coins.icon == UiArt.COIN, "C-186: the Coins row under the title (the coins land there)")
	_check(key.kind == UiCommandButton.Kind.PRIMARY and board.cards[1].get_parent() is PanelContainer,
		"C-186: Deliver is the primary key, each request on its raised row")
	_check(board.cards[1].status_label().has_theme_stylebox_override(&"normal"), "C-186: the status is a tag")
	var sent: Dictionary = await town.board_command({"type": "deliver_request", "request": 1})
	var farm: Dictionary = store.read().farm
	_check(sent.ok and farm.coins == 46 and not farm.bag.has("crop_carrot") and farm.requests_done == 1, "Deliver: 3 carrots go, 46 coins come, the count is saved")
	_check(farm.board.slots[0].req != null and int(farm.board.slots[0].req.id) == 3, "the delivered slot shows its new request at once")
	await process_frame
	_check(town.board.cards.has(3) and not town.board.cards.has(1), "the list follows: the new request in its row")
	_check(host.find_children("*", "UiGainFloat", true, false).size() == 1, "the coins float up from the key (the v3 float, C-185 R-02)")
	_check(town.board.coins.value == "46", "the Coins row follows: 46")
	board.open_request(2)
	_check(board.page == "request" and board.find_child("DropRequest", true, false) != null, "the tracked request's sheet offers Drop request")
	var header: UiObjectHeader = board.find_children("*", "UiObjectHeader", true, false)[0]
	_check(header.title == "Egg Basket" and header.state == "Tracked" and header.effect == "Bring the required eggs to the Request Board.",
		"BOARD-1: title, state and what to bring where")
	_check(town.step_back() and board.page == "list", "Back goes from the sheet to the list")
	town.close()
	await process_frame
	host.queue_free()
	_clean()
	UiMotion.reduced = false

## MS-16 with motion on: a delivery plays out (Done, hold, fold) and lets the board go; with `turn`, a page turned under
## its Done row (another request's sheet, then Back) ends the motion and lets the board go at once (C-186#56): the list
## follows the farm again, so 2 eggs in the bag make the egg row's key Deliver.
func _turned(turn: bool) -> void:
	UiMotion.reduced = false
	var what := "turned" if turn else "played out"
	var store := LocalStore.new(PARCEL, DIR)
	var clock := [T0 + H]
	store.now_ms = func() -> int: return clock[0]
	store._save(_board_farm({"crop_carrot": 3}), 4)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	await _settle(town)
	var board = town.board
	var sent: Dictionary = await town.board_command({"type": "deliver_request", "request": 1})
	_check(sent.ok and board.hold, "motion (%s): the board holds its list while the delivery plays" % what)
	if turn:
		await create_timer(0.1).timeout
		board.open_request(2)
		board.back_to_list()
	# C-211: while the delivered row shows Done (its needs gone) it keeps its height: the egg row under it stays put.
	if not turn:
		var egg_at: float = board.page_box.get_node(^"Row_2").position.y
		await create_timer(0.5).timeout
		var done_row: Control = board.page_box.get_node_or_null(^"Row_1")
		_check(done_row != null and board.cards[1].status_label().text == "Done"
			and is_equal_approx(board.page_box.get_node(^"Row_2").position.y, egg_at),
			"motion: the Done row keeps its height, the egg row does not jump")
	# C-211 (C-186#82): the egg row under the delivered one, rebuilt with the list, slides to its new place.
	var egg_ys := []
	var end := Time.get_ticks_msec() + 2000
	while Time.get_ticks_msec() < end:
		await process_frame
		var egg: Control = board.page_box.get_node_or_null(^"Row_2")
		if egg != null and not board.hold and (egg_ys.is_empty() or not is_equal_approx(egg.position.y, float(egg_ys.back()))):
			egg_ys.append(egg.position.y)
	_check(not board.hold and board.page == "list" and board.cards.has(3) and not board.cards.has(1),
		"motion (%s): the board is let go, the new request in its row" % what)
	if not turn:
		var egg_row: Control = board.page_box.get_node(^"Row_2")
		_check(egg_ys.size() >= 3 and is_equal_approx(float(egg_ys.back()), egg_row.position.y),
			"motion: the egg row slides to its new place (C-211), not a jump: %s" % [egg_ys.map(func(y): return roundi(y))])
		var rows: Array = board.page_box.get_children().filter(func(n): return n is PanelContainer)
		var sep: int = board.page_box.get_theme_constant(&"separation")
		_check(rows.size() == 2 and is_equal_approx(rows[1].position.y, rows[0].position.y + rows[0].size.y + sep) and rows[1].modulate.a == 1.0,
			"motion: the new row rose to its own place in the list, below the row above (not where the list's first layout put it)")
		_check(board.page_box.get_signal_connection_list(&"sort_children").is_empty(), "motion: the rise lets go of the list's sorts")
	var saved := store.read()
	var farm: Dictionary = saved.farm
	farm.bag["egg"] = 2
	store._save(farm, int(saved.farm_version))
	await town._reload_board()
	_check(town.board.cards.has(2) and town.board.cards[2].command_button().reason == "",
		"motion (%s): the list follows the farm again: 2 eggs make the egg row Deliver" % what)
	town.close()
	await process_frame
	host.queue_free()
	_clean()

## Drop request → BOARD-3 → Dropped; the slot waits 8 h, then the read draws again.
func _drop() -> void:
	var store := LocalStore.new(PARCEL, DIR)
	var clock := [T0 + H]
	store.now_ms = func() -> int: return clock[0]
	store._save(_board_farm({}), 4)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	await _settle(town)
	var board = town.board
	board.open_request(2)
	board.confirm_drop()
	_check(board.page == "drop" and board.find_child("Drop", true, false) is UiCommandButton, "BOARD-3: the destructive Drop request")
	var dropped: Dictionary = await town.board_command({"type": "drop_request", "request": 2})
	_check(dropped.ok and board.page == "dropped", "the server took it: Dropped")
	var farm: Dictionary = store.read().farm
	_check(farm.board.slots[1].req == null and int(farm.board.slots[1].refill_at) == T0 + 9 * H, "the slot refills 8 h after the drop")
	board.back_to_list()
	_check(board.cards.size() == 1 and board.find_children("*", "Label", true, false).any(func(l): return l.text == "8h"), "the list: one request, `Next request 8h`")
	# C-211 (C-185 §3.6): the dropped request's row stands in its place (after the first request's) and folds away.
	var gone: Control = board.page_box.get_node_or_null(^"Gone_2")
	_check(gone != null and gone.get_index() == board.cards[1].get_parent().get_index() + 1, "back on the list, the dropped row stands in its place")
	await create_timer(0.1).timeout
	_check(is_instance_valid(gone) and gone.scale.y < 1.0 and gone.scale.y > 0.0, "…folding away (%.2f)" % (gone.scale.y if is_instance_valid(gone) else -1.0))
	await create_timer(0.5).timeout
	_check(board.page_box.get_node_or_null(^"Gone_2") == null and board.cards.size() == 1
		and board.page_box.get_signal_connection_list(&"sort_children").is_empty(), "…and is gone; the list closed up and let go of its sorts")
	var first: Control = board.cards[1]
	await create_timer(1.2).timeout
	_check(is_instance_valid(first) and board.cards[1] == first, "an unchanged list is not rebuilt on the second's tick (its key keeps its node)")
	clock[0] = T0 + 9 * H
	await town._reload_board()
	_check(town.board.cards.size() == 2, "8 h later the read brings a new request")
	town.close()
	await process_frame
	host.queue_free()
	_clean()

## C-696 (owner SEN-Q-1096 / Q-1104 / Q-1107 / Q-1108 / Q-1115 / Q-1117, design C-695 v7): a combo order on the list and
## its sheet. One tile per kind in the rules' order, ready only when every kind is, its kinds' prices plus 40; every row
## the compact layout: the key top right beside the title and Reward lines, the tiles in four equal columns (the fifth
## under the first), a long name on its own line; a short combo's key is a grey Deliver; the sheet's tiles in the same
## four columns of its 336.
func _combo() -> void:
	UiMotion.reduced = true
	var rules := ParcelFarm.rules()
	var parts := [{"template": "fresh_greens", "item": "crop_carrot", "qty": 5}, {"template": "timber_run", "item": "wood", "qty": 6},
		{"template": "stone_order", "item": "stone", "qty": 6}, {"template": "egg_basket", "item": "egg", "qty": 3},
		{"template": "fresh_catch", "item": "@common_fish", "qty": 3}, {"template": "home_cooking", "item": "@dish_tier_1", "qty": 2}]
	var farm := _board_farm({"crop_carrot": 5, "wood": 6, "stone": 6, "egg": 3, "fish_carp": 3, "dish_herbal_tea": 1})
	farm.board.slots[0].req = {"id": 1, "template": "combo_order", "item": "@combo", "qty": 25, "bonus": 40, "drawn_at": T0, "status": "accepted",
		"parts": parts}
	var m: Dictionary = Board.model(rules, farm, T0 + H)
	var c: Dictionary = m.cards[0]
	_check(c.title == "Combo Order" and c.needs.map(func(n): return n.name) == ["Carrot", "Timber", "Stone", "Egg", "Common Fish", "Simple Dish"]
		and c.needs.map(func(n): return [n.have, n.need]) == [[5, 5], [6, 6], [6, 6], [3, 3], [3, 3], [1, 2]] and c.facts == [],
		"combo: one tile per kind in the rules' order, no count line (%s)" % [c.needs.map(func(n): return [n.name, n.have, n.need])])
	_check(c.status == "Tracked" and c.command == "Deliver" and c.reason == "Deliver" and c.cmd.is_empty(),
		"combo: one dish short of all six: not ready, a grey Deliver with no gap (%s)" % [c])
	# 5 × 12 + 6 × 2 + 6 × 2 + 3 × 20 + 3 × 4 (carp) + 3 + 3 (the dish short at the cheapest) + 40.
	_check(c.reward == "%d coins" % (60 + 12 + 12 + 60 + 12 + 6 + 40), "combo: Reward is the kinds' prices plus 40 (%s)" % c.reward)
	_check(c.noun == "items" and Board.COPY.effect % c.noun == "Bring the required items to the Request Board.", "combo: its sheet says `the required items`")
	farm.bag["dish_herbal_tea"] = 2
	var ready: Dictionary = Board.model(rules, farm, T0 + H).cards[0]
	_check(ready.status == "Ready to deliver" and ready.reason == "" and ready.cmd == {"type": "deliver_request", "request": 1},
		"combo: every kind in the bag: Deliver")
	farm.bag["dish_herbal_tea"] = 1
	# The drawer: the combo row and the plain one, compact.
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + H
	store._save(farm, 4)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	await _settle(town)
	for i in 4: await process_frame
	var board = town.board
	var card: UiBoardCard = board.cards[1]
	var key := card.command_button()
	_check(card.compact and key.is_unavailable() and key.text == "Deliver", "combo row: compact, its key a grey Deliver (%s)" % key.text)
	var row := card.get_parent() as Control
	var lines := card.find_child("Lines", true, false) as Control
	var kr := key.get_global_rect()
	var rr := row.get_global_rect()
	var lr := lines.get_global_rect()
	_check(absf(kr.end.x - (rr.end.x - 12)) < 1.0 and kr.position.x >= lr.end.x + 7.0 and absf(kr.get_center().y - lr.get_center().y) < 1.5,
		"combo row: the key top right, 104 wide, centred beside the title and Reward lines (key %s lines %s row %s)" % [kr, lr, rr])
	var tiles: Array = card.need_tiles()
	var grid := tiles[0].get_parent() as UiNeedGrid
	var col := grid.column_width()
	_check(grid != null and is_equal_approx(col, grid.size.x / 4.0) and is_equal_approx(grid.size.x, rr.size.x - 24),
		"combo row: four equal columns across the row (%s of %s)" % [col, grid.size.x])
	var centred := true
	for i in tiles.size():
		var t := tiles[i] as Control
		centred = centred and absf(t.position.x + t.size.x * 0.5 - col * (i % 4 + 0.5)) < 1.0
	_check(centred, "combo row: each tile centred in its column")
	var mid := func(t: Control) -> float: return t.position.x + t.size.x * 0.5
	_check(tiles.size() == 6 and tiles[4].position.y > tiles[0].position.y + 40 and absf(mid.call(tiles[4]) - mid.call(tiles[0])) < 1.0
		and absf(mid.call(tiles[5]) - mid.call(tiles[1])) < 1.0 and tiles.slice(0, 4).all(func(t): return is_equal_approx(t.position.y, tiles[0].position.y)),
		"combo row: four a line, top-aligned; the fifth starts the next line under the first, the columns line up")
	_check((tiles[4] as UiNeedTile).stacked() and not (tiles[0] as UiNeedTile).stacked(),
		"combo row: `Common Fish 3/3` does not fit a 78 column: the name on its own line, `Carrot 5/5` stays one line")
	_check(board.cards[2].need_tiles().size() == 1 and board.cards[2].compact and board.cards[2].find_children("*", "UiNeedGrid", true, false).size() == 1,
		"the plain row is the same compact layout")
	board.refuse(card)
	_check(key.text == "Deliver" and town.find_children("*", "UiToast", true, false).is_empty(), "a tap on the grey key says nothing (it shakes)")
	# C-704 (SEN-C-701 design v2 §2): the short tile flashes amber, as on every HAND-IN row (no longer action/danger).
	_check(tiles[5].modulate == UiTokens.COLOR_AMBER and tiles.slice(0, 5).all(func(t): return t.modulate == Color.WHITE),
		"a tap on the grey key flashes the short Simple Dish tile amber (%s)" % [tiles[5].modulate])
	board.open_request(1)
	await process_frame
	await process_frame
	var header: UiObjectHeader = board.find_children("*", "UiObjectHeader", true, false)[0]
	var sheet_grid := board.find_child("Needs", true, false) as UiNeedGrid
	_check(header.title == "Combo Order" and header.effect == "Bring the required items to the Request Board." and sheet_grid != null
		and sheet_grid.tiles().size() == 6 and is_equal_approx(sheet_grid.column_width(), sheet_grid.size.x / 4.0),
		"combo sheet: Combo Order, `the required items`, its six tiles in the same four columns (%s)" % [sheet_grid.size if sheet_grid else null])
	# C-704 (V-2538): `Simple Dish 1/2` leaves less than 4 of the sheet's 84 column: it folds as it does on the list's 78.
	var dish := sheet_grid.tiles()[5] as UiNeedTile
	_check(dish.item_name == "Simple Dish" and dish.stacked() and dish.size.x <= sheet_grid.column_width(),
		"combo sheet: Simple Dish folds its name in the 84 column, as on the list (%.0f)" % dish.size.x)
	# The fold rule on its own: one line only with UiNeedTile.FIT_ROOM (4) of the column to spare.
	var probe := UiNeedTile.new("Simple Dish", 1, 3, UiNeedTile.Size.S)
	root.add_child(probe)
	var wide := probe.get_combined_minimum_size().x
	probe.fit_width(wide)
	var at_width := probe.stacked()
	probe.fit_width(wide + UiNeedTile.FIT_ROOM)
	_check(at_width and not probe.stacked(), "a tile exactly as wide as its column folds; with 4 to spare it stays one line (%.0f)" % wide)
	probe.free()
	town.close()
	host.queue_free()
	await process_frame
	_clean()

## SEN-C-844 (final plan R18, owner SEN-Q-1363: one a player day, +200): the daily order's rules as the server's, its row under the slots'
## rows (title, Reward with `Ends in`, never greyed by the day's cap), its sheet without `Drop request ›`, a delivery that folds it away.
func _daily_order() -> void:
	UiMotion.reduced = true
	var rules := ParcelFarm.rules()
	var w: Dictionary = rules.requests.daily_order
	_check(w == {"template": "daily_order", "min_level": 6, "bonus": 200,
		"sizes": [{"buildings": 1, "goods": [1, 1], "goods_qty": [1, 1], "raw": [2, 3]}, {"buildings": 3, "goods": [3, 5], "goods_qty": [1, 2], "raw": [0, 0]}],
		"raw_qty": {"fresh_greens": [5, 6], "timber_run": [6, 8], "stone_order": [6, 8], "egg_basket": [3, 4], "fresh_milk": [2, 2], "wool_bundle": [2, 2]}},
		"daily order rules: Lv6, +200 (SEN-Q-1363), 1 good + 2–3 raw kinds below 3 kinds of building, 3–5 goods from 3 (%s)" % [w])
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(change: Callable) -> bool:
		var r: Dictionary = raw.duplicate(true)
		change.call(r.requests.daily_order)
		return ParcelFarm.parse_rules(r).is_empty()
	_check(not bad.call(func(_w): pass), "daily order rules: the shipped ones read")
	_check(bad.call(func(x): x.template = "combo_order") and bad.call(func(x): x.template = "fresh_greens"), "daily order rules: a template another has refused")
	_check(bad.call(func(x): x.min_level = 0) and bad.call(func(x): x.bonus = 10001), "daily order rules: Lv1 up, bonus to 10000")
	_check(bad.call(func(x): x.sizes = []) and bad.call(func(x): x.sizes = [x.sizes[1]]) and bad.call(func(x): x.sizes[1].buildings = 1),
		"daily order rules: sizes from 1 kind of building, rising")
	_check(bad.call(func(x): x.sizes[0].goods = [2, 1]) and bad.call(func(x): x.sizes[0].raw = [0, 8]), "daily order rules: ranges low to high, 8 kinds at most")
	_check(bad.call(func(x): x.raw_qty = {"workshop_goods": [1, 2]}) and bad.call(func(x): x.raw_qty = {"fresh_greens": [3, 2]}),
		"daily order rules: raw kinds are item templates, counts low to high")
	# The day: T0 is the 11-22 player day; it rolls over 8 hours after T0.
	var day_end := ParcelFarm.next_rollover(rules, T0)
	_check(day_end == T0 + 8 * H and ParcelFarm.day_key(rules, T0) == "2026-11-22", "daily order: the 11-22 player day ends at T0 + 8 h")
	_check(Board.ends_span(3 * 24 * H + 4 * H) == "3d" and Board.ends_span(24 * H - 1) == "24h"
		and Board.ends_span(4 * H + 20 * 60000) == "5h" and Board.ends_span(60000) == "1h",
		"daily order: one unit (C-844#6): hours rounded up `5h` under a day")
	# Drawn on the farm's own read: Lv6 with a mill.
	var farm := _board_farm({})
	farm.level = 6
	farm.buildings.append({"id": 5, "type": "mill", "model": "mill", "x": 30, "y": 20, "width": 3, "depth": 3, "rotation": 0, "built_at": T0})
	var v := ParcelFarm.view(rules, farm, T0 + H)
	var r: Dictionary = v.board.daily_order.req
	_check(v.board.daily_order.day == "2026-11-22" and r.template == "daily_order" and r.bonus == 200 and r.parts[0].item == "wheat_flour"
		and r.parts[0].qty == 1 and r.parts.size() in [3, 4] and int(r.drawn_at) == day_end - 24 * H,
		"daily order: Lv6 with a mill draws 1 wheat flour + 2–3 raw kinds, dated the day's start (%s)" % [r])
	_check(not ParcelFarm.view(rules, _board_farm({}), T0 + H).board.has("daily_order"), "daily order: none at Lv1")
	# Its id is DAILY_ORDER_ID_BASE + the player day's index and takes no `seq`; a slot refilled between a read and the first command
	# leaves it as read (V-2974, C-844#27).
	_check(int(r.id) == ParcelFarm.DAILY_ORDER_ID_BASE + ParcelFarm.day_index(rules, T0) and int(v.board.seq) == 2,
		"daily order: id outside the slots' seq (%d, seq %d)" % [int(r.id), int(v.board.seq)])
	var unsaved := farm.duplicate(true)
	unsaved.board.slots[1] = {"req": null, "refill_at": T0 + 2 * H}
	var read := ParcelFarm.view(rules, unsaved, T0 + H)
	var tracked := ParcelFarm.apply(rules, unsaved, [{"type": "accept_request", "request": int(read.board.daily_order.req.id)}], T0 + 3 * H)
	var after: Dictionary = tracked.state.board.daily_order.req.duplicate(true) if tracked.ok else {}
	after["status"] = "open"
	_check(read.board.slots[1].req == null and tracked.ok and tracked.state.board.slots[1].req != null
		and int(tracked.state.board.slots[1].req.id) != int(read.board.daily_order.req.id) and after == read.board.daily_order.req
		and tracked.state.board.daily_order.req.status == "accepted", "daily order: a slot refilled after the read leaves it (kinds, id) as read")
	# The list: the slots' rows, then the daily order.
	for p: Dictionary in r.parts: v.bag[p.item] = int(v.bag.get(p.item, 0)) + int(p.qty)
	v.bag["crop_carrot"] = int(v.bag.get("crop_carrot", 0)) + 3   # both slots ready too: the cap greys their keys
	v.bag["egg"] = int(v.bag.get("egg", 0)) + 2
	v.board.merge({"day": ParcelFarm.day_key(rules, T0 + H), "done_today": 6, "bonus_today": 100}, true)
	var m: Dictionary = Board.model(rules, v, T0 + H)
	var base := 0
	for p: Dictionary in r.parts: base += ParcelFarm.floor_price(rules, p.item) * int(p.qty)
	var c: Dictionary = m.cards[2]
	_check(m.cards.size() == 3 and c.title == "Daily Order" and c.id == int(r.id) and c.noun == "items" and c.needs.size() == r.parts.size(),
		"daily order row: the third row, `Daily Order`, one tile per kind (%s)" % [c])
	_check(c.reward == "%d coins · Ends in 7h" % (base + 200), "daily order row: Reward is its kinds' prices + 200 whatever the day's bonus, then `Ends in` (%s)" % c.reward)
	_check(c.status == "Ready to deliver" and c.reason == "" and c.cmd == {"type": "deliver_request", "request": int(r.id)} and m.cards[0].cmd.is_empty() and m.cards[1].cmd.is_empty(),
		"daily order row: at the day's cap the slots' keys are grey, the daily order's still goes")
	var paid := ParcelFarm.apply(rules, v, [{"type": "deliver_request", "request": int(r.id)}], T0 + H)
	_check(paid.ok and int(paid.state.coins) - int(v.coins) == base + 200 and paid.state.board.daily_order.req == null and int(paid.state.board.done_today) == 6
		and int(paid.state.requests_done) == int(v.requests_done), "daily order: delivered at the cap, paid in full (+200), outside the day's counts")
	var dropped := ParcelFarm.apply(rules, v, [{"type": "drop_request", "request": int(r.id)}], T0 + H)
	_check(not dropped.ok and dropped.code == "CANNOT_DROP", "daily order: it cannot be dropped (%s)" % [dropped.get("code")])
	_check(Board.model(rules, paid.state, T0 + H).cards.size() == 2 and Board.model(rules, ParcelFarm.view(rules, paid.state, day_end + H), day_end + H).cards.size() == 3,
		"daily order: delivered, no row until the rollover; then the next day's")
	# The drawer: three rows, the daily order's sheet without Drop, a delivery folding the row away.
	v.board.merge({"done_today": 0, "bonus_today": 0}, true)
	v.board.daily_order.req.status = "accepted"
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0 + H
	store._save(v, 4)
	var host := Control.new()
	host.size = Vector2(360, 800)
	root.add_child(host)
	var town: Control = Town.open(host, Town.BOARD, store, PARCEL, DIR.path_join("met.json"))
	await _settle(town)
	for i in 4: await process_frame
	var board = town.board
	board.now_ms = func() -> int: return T0 + H
	var rows: Array = board.page_box.get_children().filter(func(n): return str(n.name).begins_with("Row_"))
	_check(rows.size() == 3 and rows[2].name == "Row_%d" % int(r.id) and (board.cards[int(r.id)] as UiBoardCard).compact,
		"daily order drawer: the daily order is the third compact row (%s)" % [rows.map(func(n): return n.name)])
	board.open_request(int(r.id))
	await process_frame
	await process_frame
	var header: UiObjectHeader = board.find_children("*", "UiObjectHeader", true, false)[0]
	_check(header.title == "Daily Order" and board.find_child("DropRequest", true, false) == null and board.find_child("Needs", true, false) != null,
		"daily order sheet: `Daily Order`, its tiles, no `Drop request ›` though tracked")
	board.back_to_list()
	await process_frame
	var coins_before := int(town.farm.coins)
	await town.board_command({"type": "deliver_request", "request": int(r.id)})
	await _settle(town)
	for i in 4: await process_frame
	_check(int(town.farm.coins) - coins_before == base + 200 and town.farm.board.daily_order.req == null and not board.cards.has(int(r.id))
		and board.cards.size() == 2, "daily order drawer: delivered, +%d, its row gone, the two slots' rows stay" % (base + 200))
	town.close()
	host.queue_free()
	await process_frame
	_clean()

func _settle(town: Control) -> void:
	var deadline := Time.get_ticks_msec() + 5000
	await process_frame
	while town.busy and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame

func _welcomed() -> Dictionary:
	return ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"hoe_starter": 1}, "welcomed_at": T0})

## A farm with a coop whose board holds 3 carrots (open) and 2 eggs (tracked), drawn at T0.
func _board_farm(bag: Dictionary) -> Dictionary:
	var s := _welcomed()
	s.bag.merge(bag, true)
	s.buildings = [{"id": 2, "type": "coop", "model": "chicken_yard", "x": 10, "y": 10, "width": 7, "depth": 5, "rotation": 0, "built_at": T0,
		"animals": ["hen_white"]}]
	s.board = {"slots": [
		{"req": {"id": 1, "template": "fresh_greens", "item": "crop_carrot", "qty": 3, "bonus": 10, "drawn_at": T0, "status": "open"}, "refill_at": T0},
		{"req": {"id": 2, "template": "egg_basket", "item": "egg", "qty": 2, "bonus": 20, "drawn_at": T0, "status": "accepted"}, "refill_at": T0},
	], "seq": 2, "day": null, "done_today": 0, "bonus_today": 0}
	return s

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
