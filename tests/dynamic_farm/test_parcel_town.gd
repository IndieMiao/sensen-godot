extends SceneTree
## C-59: the market (Jasmine) and the carpenter (Scott), on the local stand-in for the
## parcel save (C-58 rules mirrored in parcel_farm.gd). Headless: portraits stay blank, the flow and saves are real.
## C-152: Scott upgrades the farm (Upgrade Farm → the upgrade sheet → upgrade_farm).
## SEN-C-776 (final plan §9–10; replaces C-181 / C-182's priced blueprints and C-58's first-sale coop blueprint): Scott gives
## the barn's blueprint from Lv3 and the pen's from Lv5, free and once (`Take Barn Blueprint`, grey `Barn Blueprint · Farm Lv3` below),
## and sells the land steps through Expand Land (the land sheet). C-264: a locked key on Scott's card is the grey bar.
## C-197: Jasmine's seed aid (owner SEN-Q-281): the client rules against the server's on the shared cases
## (fixtures/seed_aid_cases.json, also run by server/test/parcels/seed_aid.test.ts) and her greeting giving the seeds.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
## Loaded at run time: these use autoloads (Avatar, Localization), which a preload here would compile before.
var Town: GDScript
var Portraits: GDScript
const T0 := 1795392000000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_town_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
## C-231: the seeds Jasmine sells, in the rules' order (carrot first).
## SEN-C-778 (R48): Jasmine's seeds, from Farming 2 on (the three starter seeds are the home stall's); SEN-C-775's batch-2
## seeds after the 0.4.8 ones.
const SEEDS := ["seed_cabbage", "seed_corn", "seed_pumpkin", "seed_pineapple", "seed_sweet_potato", "seed_strawberry", "seed_melon",
	"seed_pea", "seed_lettuce", "seed_beet", "seed_tomato", "seed_soybean", "seed_onion", "seed_cotton",
	"seed_grape", "seed_chili", "seed_tea", "seed_sunflower", "seed_artichoke"]
## SEN-C-777: Cooking 10's experience (the kitchen upgrades open at Cooking 3 / 6 / 10).
const COOKING_10 := 1400.0
## SEN-C-778 (R47): the home stall's shelf and the tackle stall's.
const STALL_GOODS := ["seed_carrot", "seed_wheat", "seed_potato", "wood", "stone"]
const TACKLE := ["rod_reed", "rod_carbon", "bait_worm", "bait_lure"]
## SEN-C-775: Farming experience at level 2 (Jasmine's cabbage and corn).
var FARMING_2 := 72
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	Portraits = load("res://modules/p0/p0_keeper_portraits.gd")
	_clean()
	_rules()
	_commands()
	await _market()
	await _counter_panel()
	await _short_screen_toasts()
	await _buy()
	await _home_stall_limits()
	await _market_shelf()
	await _tackle()
	await _carpenter()
	await _upgrade()
	await _level_card_first_frame()
	await _expand_land()
	await _kitchen_upgrades()
	await _hand_in_rows()
	await _failures()
	await _entries()
	_seed_aid_rules()
	await _seed_aid()
	_portraits()
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_TOWN checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

func _rules() -> void:
	var eco: Dictionary = ParcelFarm.rules().economy
	# SEN-C-777: the 37 processed goods' prices are test_processing.gd's (raisins 146 among them, shared with SEN-C-779's grape
	# trellis line, C-777#9); the rest as they were.
	var sold: Dictionary = eco.sell_prices.duplicate()
	for id: String in ParcelFarm.rules().processing.recipes: sold.erase(id)
	# SEN-C-780: the golden pumpkin 300 and the amber lamp, bell chime and pearl hairpin 260 / 240 / 280 are test_rare.gd's.
	for id in ["crop_golden_pumpkin", "amber_lamp", "bell_chime", "pearl_hairpin"]: sold.erase(id)
	# SEN-C-775: the twelve batch-2 crops and the three fruits at C-748 final §6.
	_check(sold == {"crop_carrot": 12, "crop_wheat": 3, "crop_potato": 6, "crop_cabbage": 13, "crop_corn": 5, "crop_pumpkin": 22,
		"crop_pineapple": 25, "crop_sweet_potato": 10, "crop_strawberry": 8, "crop_melon": 27,
		"crop_pea": 6, "crop_lettuce": 14, "crop_beet": 8, "crop_tomato": 6, "crop_soybean": 4, "crop_onion": 5, "crop_cotton": 6, "crop_grape": 6,
		"crop_chili": 6, "crop_tea": 8, "crop_sunflower": 8, "crop_artichoke": 20, "fruit_lemon": 10, "fruit_apple": 15, "fruit_avocado": 40,
		"wood": 2, "wild_herb": 1, "stone": 2, "egg": 20, "milk": 45, "wool": 30,
		"fish_crucian": 3, "fish_carp": 4, "fish_mullet": 4, "fish_perch": 7, "fish_bass": 7, "fish_mackerel": 8, "fish_seabass": 14,
		"fish_trout": 8, "fish_arctic_char": 9, "fish_koi": 13, "fish_catfish": 14, "fish_sturgeon": 28, "fish_eel": 30, "fish_salmon": 32,
		"crab": 20},
		"C-30#36 prices: carrot 12, wood 2, herb 1, stone 2; C-154 egg 20; C-181 milk 45; C-182 wool 30; C-231 the new crops (SEN-Q-342); C-232 the seven fish at P0's; C-309 the 0.4.8 crops (SEN-Q-468); C-310 seven more at P0's (SEN-Q-468); SEN-C-779 the lines' crab 20 and raisins 146 (SEN-C-815)")
	# SEN-C-776 (R23–R26): the cottage, well and coop blueprints from the start; the barn's from Lv3, the pen's from Lv5,
	# free at Scott's (their old prices are their first building's coins now).
	_check(eco.blueprints == {"cottage": {"start": true, "min_level": 1}, "well": {"start": true, "min_level": 1},
		"coop": {"start": true, "min_level": 1}, "barn": {"start": false, "min_level": 3}, "sheep_pen": {"start": false, "min_level": 5},
		# SEN-C-777 (R27): the processing buildings' (test_processing.gd).
		"mill": {"start": false, "min_level": 3}, "workbench": {"start": false, "min_level": 4}, "oven": {"start": false, "min_level": 5},
		"jam_pot": {"start": false, "min_level": 7}, "dairy": {"start": false, "min_level": 8}, "loom": {"start": false, "min_level": 9},
		"tea_house": {"start": false, "min_level": 11}, "press": {"start": false, "min_level": 12}},
		"the blueprints: three from the start, the barn's at Lv3 and the pen's at Lv5 (%s)" % eco.blueprints)
	_check(ParcelFarm.rules().buildings.barn.coins == 600 and ParcelFarm.rules().buildings.sheep_pen.coins == 1200,
		"the barn's first one 600 coins, the pen's 1,200")
	_check(eco.buy_prices == {"seed_carrot": 9, "seed_wheat": 4, "seed_potato": 9, "seed_cabbage": 10, "seed_corn": 11, "seed_pumpkin": 17,
		"seed_pineapple": 20, "seed_sweet_potato": 15, "seed_strawberry": 17, "seed_melon": 20,
		"seed_pea": 7, "seed_lettuce": 8, "seed_beet": 9, "seed_tomato": 8, "seed_soybean": 8, "seed_onion": 10, "seed_cotton": 12, "seed_grape": 14,
		"seed_chili": 12, "seed_tea": 15, "seed_sunflower": 20, "seed_artichoke": 25,
		"rod_reed": 80, "rod_carbon": 600, "bait_worm": 2, "bait_lure": 6, "copper_ingot": 60, "iron_ingot": 120, "wood": 10, "stone": 20},
		"C-149: carrot seeds at 9, the P0 seed price; C-231 the five new seeds (SEN-Q-342); C-232 the rods and baits (SEN-C-223 §6.2); C-309 the four 0.4.8 seeds (SEN-Q-468); SEN-C-775 the twelve batch-2 seeds; SEN-C-778 Timber 10, Stone 20 (final plan §14); SEN-C-777 the ingots (R21)")
	# SEN-C-778 (final plan §14 R47 / R48): who sells what.
	_check(eco.shops == {"home_stall": {"goods": STALL_GOODS, "daily": {"wood": 20, "stone": 20}}, "tackle_stall": {"goods": TACKLE, "daily": {}}},
		"the stalls: the home stall's starter seeds, Timber and Stone (20 each a day), the pier's tackle (%s)" % eco.shops)
	_check(ParcelFarm.shop_prices(ParcelFarm.rules(), ParcelFarm.MARKET_SHOP).keys() == SEEDS + ["copper_ingot", "iron_ingot"],
		"Jasmine: the seeds from Farming 2 on; SEN-C-777 (R21) the copper and iron ingots")
	_check(ParcelFarm.shop_prices(ParcelFarm.rules(), Town.HOME_STALL) == {"seed_carrot": 9, "seed_wheat": 4, "seed_potato": 9, "wood": 10, "stone": 20},
		"the home stall's prices, the final plan's")
	var bad_shops := func(shops: Variant) -> bool:
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/farm/data/dynamic_farm.json"))
		raw.economy.shops = shops
		return ParcelFarm.parse_rules(raw).is_empty()
	_check(not bad_shops.call({"home_stall": {"goods": ["wood"], "daily": {"wood": 20}}}), "a stall parses")
	_check(bad_shops.call({"market": {"goods": ["wood"]}}) and bad_shops.call({"a": {"goods": ["crop_carrot"]}})
		and bad_shops.call({"a": {"goods": ["wood"]}, "b": {"goods": ["wood"]}}) and bad_shops.call({"a": {"goods": ["wood"], "daily": {"stone": 2}}})
		and bad_shops.call({"a": {"goods": ["wood"], "daily": {"wood": 0}}}) and bad_shops.call({"a": {"goods": []}}) and bad_shops.call([]),
		"a malformed stall refuses the rules, as the server's")
	var p0_carrot := {}
	var p0 = JSON.parse_string(FileAccess.get_file_as_string("res://assets/p0/p0_content.json"))
	for crop: Dictionary in p0.get("crops", []):
		if crop.get("id") == "crop_carrot": p0_carrot = crop
	_check(int(p0_carrot.get("seed_price", -1)) == eco.buy_prices.seed_carrot, "C-149: the seed price is P0's (C-137#15 question 3)")
	_check(ParcelFarm.parse_rules({"version": 1}).is_empty(), "malformed rules still read as none")
	var old := {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 2}, "welcomed_at": T0}
	var read := ParcelFarm.normalize(old)
	_check(read.coins == 0 and read.sales == 0 and read.gathered.is_empty() and read.blueprints_claimed.is_empty(), "a save from before C-58 reads as 0 coins")
	var saved := old.duplicate(true)
	saved.merge({"coins": 36, "sales": 2, "gathered": {"x": T0}, "blueprints_claimed": {"coop": T0}})
	read = ParcelFarm.normalize(saved)
	_check(read.coins == 36 and read.sales == 2 and read.gathered.x == T0 and read.blueprints_claimed.coop == T0, "economy fields are kept")
	saved.coins = -1
	_check(ParcelFarm.normalize(saved).is_empty(), "negative coins are refused")

func _commands() -> void:
	var rules := ParcelFarm.rules()
	var state := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 3, "seed_carrot": 1}, "welcomed_at": T0, "level": 2})
	# SEN-C-776: the coop's blueprint is there from the start; the barn's waits for Lv3.
	_check(ParcelFarm.apply(rules, state, [{"type": "claim_blueprint", "blueprint": "coop"}], T0).code == "BLUEPRINT_CLAIMED", "the coop's from the start")
	var low := ParcelFarm.apply(rules, state, [{"type": "claim_blueprint", "blueprint": "barn"}], T0)
	_check(low.code == "CONDITION_NOT_MET" and low.detail == {"level": 2, "min_level": 3}, "the barn's from Lv3")
	_check(ParcelFarm.apply(rules, state, [{"type": "sell", "item": "seed_carrot", "count": 1}], T0).code == "NOT_SELLABLE", "seeds are not sold")
	var short := ParcelFarm.apply(rules, state, [{"type": "sell", "item": "crop_carrot", "count": 4}], T0)
	_check(short.code == "NOT_ENOUGH" and short.detail.have == 3, "cannot sell more than the bag holds")
	_check(ParcelFarm.apply(rules, state, [{"type": "sell", "item": "crop_carrot", "count": 0}], T0).code == "SCHEMA", "count 0 is malformed")
	var sold := ParcelFarm.apply(rules, state, [{"type": "sell", "item": "crop_carrot", "count": 2, "price": 5000}], T0)
	_check(sold.ok and sold.state.coins == 24 and sold.state.bag.crop_carrot == 1 and sold.state.sales == 1, "2 carrots sell for 24; a price in the command is ignored")
	_check(state.coins == 0, "apply does not touch its input")
	var lv3: Dictionary = sold.state.duplicate(true)
	lv3.level = 3
	var batch := ParcelFarm.apply(rules, lv3, [{"type": "sell", "item": "crop_carrot", "count": 1}, {"type": "claim_blueprint", "blueprint": "barn"}, {"type": "claim_blueprint", "blueprint": "barn"}], T0)
	_check(not batch.ok and batch.code == "BLUEPRINT_CLAIMED" and batch.index == 2, "a batch claiming twice fails whole")
	var claimed := ParcelFarm.apply(rules, lv3, [{"type": "claim_blueprint", "blueprint": "barn"}], T0 + 1)
	_check(claimed.ok and claimed.state.bag == lv3.bag and claimed.state.coins == lv3.coins and claimed.state.blueprints_claimed.barn == T0 + 1,
		"the barn's blueprint is kept for good: nothing into the bag, no coins")
	_check(ParcelFarm.apply(rules, claimed.state, [{"type": "claim_blueprint", "blueprint": "barn"}], T0).code == "BLUEPRINT_CLAIMED", "only once")
	_check(ParcelFarm.apply(rules, sold.state, [{"type": "claim_blueprint", "blueprint": "chicken"}], T0).code == "UNKNOWN_BLUEPRINT", "unknown blueprints are refused")
	# C-149 buy, as the server's farm.ts: 9 a seed from the rules, too few coins refuses the whole batch.
	var bought := ParcelFarm.apply(rules, sold.state, [{"type": "buy", "item": "seed_carrot", "count": 2, "price": 0}], T0)
	_check(bought.ok and bought.state.coins == 6 and bought.state.bag.seed_carrot == 3 and bought.state.sales == 1, "2 seeds cost 18; a price in the command is ignored")
	var broke := ParcelFarm.apply(rules, sold.state, [{"type": "buy", "item": "seed_carrot", "count": 1}, {"type": "buy", "item": "seed_carrot", "count": 2}], T0)
	_check(not broke.ok and broke.index == 1 and broke.code == "NOT_ENOUGH_COINS" and broke.detail == {"coins": 15, "need": 18}, "too few coins: the batch fails whole")
	_check(sold.state.coins == 24 and sold.state.bag.seed_carrot == 1, "a refused buy leaves the state as it was")
	_check(ParcelFarm.apply(rules, sold.state, [{"type": "buy", "item": "crop_carrot", "count": 1}], T0).code == "NOT_FOR_SALE", "only the shelf's items can be bought")
	_check(ParcelFarm.apply(rules, sold.state, [{"type": "buy", "item": "seed_carrot", "count": 0}], T0).code == "SCHEMA", "count 0 is malformed")
	_check(ParcelFarm.apply(rules, sold.state, [{"type": "buy", "item": "seed_carrot", "count": 1000}], T0).code == "SCHEMA", "at most 999 at once")
	# SEN-C-778, as the server's: a buy naming its stall must be sold there; Timber and Stone 20 a player day.
	var at := func(item: String, shop: String, n: int, from: Dictionary) -> Dictionary:
		return ParcelFarm.apply(rules, from, [{"type": "buy", "item": item, "count": n, "shop": shop}], T0)
	_check(at.call("seed_carrot", Town.HOME_STALL, 1, sold.state).ok and at.call("seed_carrot", ParcelFarm.MARKET_SHOP, 1, sold.state).code == "NOT_FOR_SALE"
		and at.call("seed_carrot", ParcelFarm.MARKET_SHOP, 1, sold.state).detail == {"item": "seed_carrot", "shop": "market"}
		and at.call("wood", Town.TACKLE_STALL, 1, sold.state).code == "NOT_FOR_SALE", "a buy at the wrong stall: NOT_FOR_SALE")
	var rich: Dictionary = sold.state.duplicate(true)
	rich.coins = 1000
	var wood: Dictionary = at.call("wood", Town.HOME_STALL, 20, rich)
	_check(wood.ok and wood.state.shop_bought == {"day": ParcelFarm.day_key(rules, T0), "counts": {"wood": 20}} and wood.state.coins == 800,
		"20 Timber: 200 coins, the day's count kept")
	var over: Dictionary = at.call("wood", Town.HOME_STALL, 1, wood.state)
	_check(over.code == "DAILY_LIMIT" and over.detail == {"item": "wood", "limit": 20, "bought": 20}, "the 21st Timber today: DAILY_LIMIT")
	_check(ParcelFarm.apply(rules, wood.state, [{"type": "buy", "item": "wood", "count": 20, "shop": Town.HOME_STALL}], T0 + ParcelFarm.DAY_MS).ok,
		"the next player day: 20 more")
	_check(ParcelFarm.normalize(wood.state).shop_bought == wood.state.shop_bought
		and not ParcelFarm.normalize(rich.merged({"shop_bought": {"day": "today", "counts": {}}})).has("shop_bought"), "the day's count reads back; a malformed one is dropped")

func _store_with(bag: Dictionary, more := {}) -> RefCounted:
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag, "welcomed_at": T0}.merged(more, true)), 3)
	return store

## C-264: the key's bar is drawn in CommandButton Kind=unavailable's grey and ink (LOCK-10), with no white outline.
func _greyed(key: UiCommandButton) -> bool:
	var box := key.get_theme_stylebox(&"normal")
	var fill: Color = box.bg_color if (box is UiStyleBox or box is StyleBoxFlat) else Color.TRANSPARENT
	return key.has_theme_stylebox_override(&"normal") and fill == UiTokens.COLOR_DISABLED \
		and key.get_theme_color(&"font_color") == UiTokens.COLOR_SECONDARY and key.get_theme_constant(&"outline_size") == 0

func _grey_bar(key: UiCommandButton, what: String) -> void:
	_check(key.bar and key.theme_type_variation == UiTokens.BUTTON_CTA_BAR and _greyed(key),
		"C-264: %s is the grey bar, not the lime of a key that acts" % what)

func _open(who: String, store: RefCounted) -> Control:
	var town: Control = Town.open(root, who, store, PARCEL, DIR.path_join("met.json"))
	for i in 4: await process_frame
	return town

## C-370: the UI motion running now, held still (paused) so a check can step it by exact times, not by frames that a busy
## host stretches. Tweens begun after this keep their own clock. A held tween leaves the list as it finishes.
func _hold_motion() -> Array:
	var held := get_processed_tweens().filter(func(tw: Tween): return tw.is_valid() and tw.is_running())
	for tw: Tween in held:
		tw.pause()
		var gone: WeakRef = weakref(tw)   # not the tween itself: a killed one never finishes, and would hold itself
		tw.finished.connect(func(): held.erase(gone.get_ref()), CONNECT_ONE_SHOT)
	return held

## The held motion moves on by `secs` (callbacks at their times, as in play).
func _step_motion(held: Array, secs: float) -> void:
	for tw: Tween in held.duplicate():
		if tw.is_valid(): tw.custom_step(secs)

## What is still going plays on by itself (the list let go: its tweens' `finished` hooks hold it).
func _release_motion(held: Array) -> void:
	for tw: Tween in held:
		if tw.is_valid(): tw.play()
	held.clear()

func _market() -> void:
	var store := _store_with({"crop_carrot": 3, "wood": 1, "seed_carrot": 2})
	var read: Dictionary = store.read()
	_check(read.ok and read.farm_version == 3 and not read.farm.bag.has("hoe_starter"), "read() does not enter the farm (no gift)")
	var town := await _open(Town.MARKET, store)
	_check(town.card != null and town.card.title == "Market · Jasmine", "Jasmine greets")
	_arched(town.card, "Jasmine")
	_check(town.card.line == Town.LINES.intro, "first meeting: the coin introduction")
	_check(town.met(Town.MARKET), "the introduction is remembered")
	town.close()
	await process_frame
	town = await _open(Town.MARKET, store)
	_check(town.card.line == Town.LINES.hello, "second meeting: no introduction again")
	_check(town.keys.trade.text == "Trade", "Jasmine's key is Trade (the P0 keeper greeting, LOCK-16)")
	town.keys.trade.activated.emit()
	await process_frame
	var counter = town.counter
	_check(counter != null and town.stack.has_drawer(), "Trade opens Jasmine's counter")
	_check(counter.sellable() == ["crop_carrot", "wood"], "the counter lists only what she buys (not seeds)")
	_check(counter.coins.value == "0", "the counter shows the parcel's coins")
	_check(counter.coins.icon == UiArt.COIN, "the counter's coins row shows the v3 coin (C-105)")
	counter.select("crop_carrot")
	var spec: Dictionary = counter.spec("crop_carrot")
	_check(spec.facts == ["12 each"] and spec.buttons[1].label == "Sell All · 36 coins", "the card reads like the main counter's")
	# SEN-C-831 (final plan R18): an input good (wheat flour) has only Sell, no Sell All; a good no recipe takes (bread) keeps both.
	var shown: Dictionary = counter.farm
	counter.farm = shown.duplicate(true)
	counter.farm.bag.merge({"wheat_flour": 4, "bread": 2}, true)
	var flour: Dictionary = counter.spec("wheat_flour")
	var bread: Dictionary = counter.spec("bread")
	counter.farm = shown
	_check(flour.buttons.size() == 1 and flour.buttons[0].id == &"sell" and flour.buttons[0].payload == {"count": 1},
		"an input good's card has Sell only (%s)" % [flour.buttons])
	_check(bread.buttons.size() == 2 and bread.buttons[1].label == "Sell All · %d coins" % (2 * int(counter.prices.get("bread", 0))),
		"a finished good keeps Sell All (%s)" % [bread.buttons])
	await town.sell("crop_carrot", 1)
	_check(town.farm.coins == 12 and town.farm.bag.crop_carrot == 2 and counter.coins.value == "12", "selling one carrot: +12 coins")
	_check(counter.keeper_bar.line == "Thanks! +12 coins", "Jasmine thanks")
	var sheet_at: int = counter.sheet.get_index()
	await town.sell("crop_carrot", 2)
	_check(town.farm.coins == 36 and not town.farm.bag.has("crop_carrot") and counter.sellable() == ["wood"], "Sell All: 36 coins, no carrots left")
	# C-211 MS-15: the sold-out card folds away in its place (clipped, shrinking), the carrot's grid icon fades.
	# C-370: the fold (200) and the icon's fade (120) run on the motion clock, held from the sale and stepped 0.1 s, then 0.25 s
	# more; wall-clock timers raced them, so one slow frame on a busy host had them over before the "…folding" look.
	var motion := _hold_motion()
	var fold: Control = counter._fold
	var ghost: Control = counter.find_child("SoldGhost", true, false)
	_check(fold != null and fold.clip_contents and counter.sheet.get_parent() == fold and fold.get_index() == sheet_at
		and ghost != null, "sold out: the card folds in its place, the carrot's icon fades")
	_check(fold != null and fold.has_meta(&"_ui_fold") and motion.has(fold.get_meta(&"_ui_fold")) and motion.size() >= 2,
		"…the fold and the icon's fade are held on the motion clock (%d tweens)" % motion.size())
	await process_frame
	# SEN-C-684: the grid is over the picked card now (the card at the panel's foot).
	_check(is_instance_valid(ghost) and ghost.size.x <= 64.0 and ghost.global_position.y < counter.sheet.get_global_rect().position.y
		and ghost.global_position.y > counter.coins.get_global_rect().position.y,
		"…the icon where its cell was, not stretched over the panel (%s)" % (ghost.get_global_rect() if is_instance_valid(ghost) else Rect2()))
	_step_motion(motion, 0.1)
	_check(is_instance_valid(fold) and fold.custom_minimum_size.y < counter.sheet.size.y and fold.custom_minimum_size.y > 0.0,
		"…folding (%.0f of %.0f)" % [fold.custom_minimum_size.y if is_instance_valid(fold) else -1.0, counter.sheet.size.y])
	_step_motion(motion, 0.25)
	_release_motion(motion)
	await process_frame   # the fold and the icon are freed at the frame's end
	_check(counter._fold == null and not counter.sheet.is_open() and counter.sheet.get_parent() == counter.body
		and counter.sheet.get_index() == sheet_at and counter.sheet.modulate.a == 1.0 and counter.find_child("SoldGhost", true, false) == null,
		"folded: the card is closed, back in its place for the next pick")
	var again: Dictionary = store.read()
	_check(again.farm.coins == 36 and again.farm.sales == 2 and not again.farm.bag.has("crop_carrot"), "coins and bag are saved")
	town.stack.close_drawer()
	await process_frame
	await process_frame
	_check(town.stack.has_card() and town.card.line == Town.LINES.hello, "closing the counter returns to Jasmine")
	town.stack.back()
	await process_frame
	_check(not is_instance_valid(town) or town.is_queued_for_deletion(), "closing the greeting leaves")

## SEN-C-684 (design SEN-C-682 D-1848, owner SEN-Q-1079): Trade opens the counter as a 336-wide modal panel — hero, name tag,
## ✕; the keeper bar without its title row and Close; Coins, shelf, divider, Bag, grid, then the picked card at the foot.
## Its top stays as the card comes and goes; a toast sits over the card, or under the panel's foot without one.
func _counter_panel() -> void:
	_clean()
	var store := _store_with({"crop_carrot": 3, "wood": 2}, {"skills": {"xp": {"farming": FARMING_2}, "firsts": []}})
	var town := await _open(Town.MARKET, store)
	town.keys.trade.activated.emit()
	await process_frame
	var counter = town.counter
	_check(counter is UiModalPanel and town.stack.drawer() == counter, "Trade opens the counter as a modal panel, in the stack's drawer layer")
	await create_timer(0.5).timeout   # the greeting's M-05, the panel's M-04 80 later, its top kept
	_panel_look(counter, "Jasmine's Market", "market")
	_check(is_equal_approx(counter.scrim.color.a, UiTokens.OPACITY_SCRIM_COUNTER) and town.stack.get_node_or_null(^"ScrimDrawer") != null
		and is_zero_approx((town.stack.get_node(^"ScrimDrawer") as ColorRect).color.a), "the counter's scrim (0.18) is the panel's; the stack's is clear")
	var bar: UiKeeperBar = counter.keeper_bar
	_check(bar.in_panel and not bar._title_row.visible and not bar._close.visible and bar.keeper == "Market · Jasmine"
		and bar.line == "Got something to sell?" and bar.role == UiKeeperBar.Role.MARKET,
		"the keeper bar: portrait, Market · Jasmine, the bubble, the market tint; the name on the tag, its Close the band's ✕")
	var order: Array = [bar, counter.coins, counter.shelf_scroll, counter.grid, counter.sheet].map(func(c: Control):
		var n: Node = c
		while n.get_parent() != counter.body: n = n.get_parent()
		return n.get_index())
	_check(order[0] < order[1] and order[1] < order[2] and order[2] < order[3] and order[3] < order[4], "top to bottom: keeper bar, Coins, shelf, (divider, Bag,) grid, the picked card (%s)" % [order])
	var top: float = counter.frame_top()
	var foot: float = counter.foot()
	counter.grid.select("crop_carrot")   # a tap on the carrot's cell
	for i in 3: await process_frame
	_check(counter.sheet.is_visible_in_tree() and is_equal_approx(counter.frame_top(), top) and counter.foot() > foot + 40.0
		and counter.sheet.get_global_rect().end.y <= counter.foot() - counter.FOOT + 0.5,
		"a pick: the card at the panel's foot, the foot lower, the top kept (%.0f → %.0f, foot %.0f → %.0f)" % [top, counter.frame_top(), foot, counter.foot()])
	await town.buy("seed_carrot", 1)   # SEN-C-778: not hers (the home stall's): refused, `That didn't work.` over the card
	await process_frame
	var card_top: float = counter.sheet.get_global_rect().position.y
	_check(town.toast.current_text() != "" and town.toast._panel.get_global_rect().end.y <= card_top + 0.5,
		"a toast with the card up sits over it (%s over %.0f)" % [town.toast._panel.get_global_rect(), card_top])
	counter.grid.clear_selection()
	for i in 3: await process_frame
	_check(not counter.sheet.is_visible_in_tree() and is_equal_approx(counter.frame_top(), top) and is_equal_approx(counter.foot(), foot),
		"the card gone: the foot back up, the top kept (top %.0f, foot %.0f)" % [counter.frame_top(), counter.foot()])
	await town.sell("crop_carrot", 1)
	await town.buy("seed_cabbage", 1)
	await process_frame
	_check(town.toast.current_text() == "Received Cabbage Seeds ×1", "bought: the toast says so (%s)" % town.toast.current_text())
	_toast_under(town, counter)
	counter.close_button().pressed.emit()
	for i in 2: await process_frame
	_check(not town.stack.has_drawer() and town.stack.has_card() and town.counter == null, "✕: back to Jasmine's greeting")
	town.keys.trade.activated.emit()
	await process_frame
	_check(town.step_back() and not town.stack.has_drawer(), "Back closes the panel too")
	town.close()
	await process_frame

## SEN-C-684: a dynamic farm buy / sell panel: 336 wide, on the screen, the tag `title`, the hero `hero_<hero>`.
func _panel_look(panel: Node, title: String, hero: String) -> void:
	var r: Rect2 = panel.frame.get_global_rect()
	var screen := root.get_visible_rect().size
	_check(panel is UiModalPanel and is_equal_approx(r.size.x, 336.0) and is_equal_approx(r.position.x, (screen.x - 336.0) * 0.5)
		and r.position.y >= 0.0 and r.end.y <= screen.y + 0.5, "a 336-wide modal panel, centred across, on the screen (%s)" % r)
	_check(panel.tag().text == title and panel.title == title and panel.hero == UiArt.hero(hero) and panel.hero_rect().visible,
		"its name tag `%s`, its hero hero_%s (%s)" % [title, hero, panel.tag().text])
	_check(panel.body.size.x == 336.0 - 2.0 * panel.SIDE, "its body 312 wide (12 each side)")

## SEN-C-684 (SEN-C-682 §1): with no decision area the toast's top is 8 under the panel's foot. SEN-C-688: where it does not
## fit whole there (SPACE_S4 over the screen's bottom), its bottom 8 above the panel's header band if the screen has the room
## over it, else over the band, centred on it — never on ✕'s hit area or the body (the cells and keys). Returns where it
## went: `under`, `above` or `over`.
func _toast_under(town: Node, panel: Node) -> String:
	var t: Rect2 = town.toast._panel.get_global_rect()
	var screen := root.get_visible_rect().size
	var band: Rect2 = panel.band()
	var body: float = panel.body.get_global_rect().position.y
	var place := "under"
	if panel.foot() + panel.TOAST_GAP + t.size.y > screen.y - UiTokens.SPACE_S4:
		place = "above" if band.position.y - UiTokens.SPACE_S4 - t.size.y >= panel.safe_top() else "over"
	var at := {
		"under": absf(t.position.y - (panel.foot() + panel.TOAST_GAP)) <= 0.5,
		"above": absf(t.end.y - (band.position.y - UiTokens.SPACE_S4)) <= 0.5,
		"over": t.get_center().distance_to(band.get_center()) <= 0.5 and t.end.y <= body + 0.5,
	}
	_check(town.toast.current_text() != "" and at[place] and is_equal_approx(t.size.x, ToastLayer.NARROW_WIDTH)
		and not t.intersects(panel.close_rect()) and t.position.y >= 0.0 and t.end.y <= screen.y,
		"the toast %s the panel, off ✕ and its cells and keys (%s; foot %.0f, band %s, body from %.0f)" % [place, t, panel.foot(), band, body])
	return place

## SEN-C-688 (SEN-C-684#21, #43, #53): the counter with three bag rows (15 sellable stacks) and nothing picked. On the tests'
## 360 × 640 screen its foot leaves no room under it and its top none over its band: the toast goes over the band (the hero
## and name tag's strip), centred, off ✕, the grid's cells and the shelf's keys. Opened on 360 × 800 and the screen then cut
## to 640, the top it keeps leaves the room over the band: the toast goes 8 above it.
func _short_screen_toasts() -> void:
	var was := root.size
	var bag := {}
	for id in ["crop_carrot", "crop_wheat", "crop_potato", "crop_cabbage", "crop_corn", "crop_pumpkin", "crop_pineapple",
			"crop_sweet_potato", "crop_strawberry", "crop_melon", "wood", "wild_herb", "stone", "egg", "milk"]:
		bag[id] = 2
	for screen: Vector2i in [Vector2i(360, 640), Vector2i(360, 800)]:
		_clean()
		root.size = screen
		var store := LocalStore.new(PARCEL, DIR)
		store.now_ms = func() -> int: return T0
		store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag.duplicate(),
			"coins": 200, "welcomed_at": T0, "skills": {"xp": {"farming": FARMING_2}, "firsts": []}}), 3)
		var town := await _open(Town.MARKET, store)
		town.keys.trade.activated.emit()
		await process_frame
		var counter = town.counter
		await create_timer(0.5).timeout   # M-04, its top kept
		_check(counter.grid.shown_items().size() == 15 and not counter.sheet.is_visible_in_tree(), "15 stacks, three rows, nothing picked")
		if screen.y == 800:
			root.size = Vector2i(360, 640)   # the screen cut: the top stays, the grid gives way, the foot at the screen's foot
			for i in 4: await process_frame
		await town.buy("seed_corn", 1)   # SEN-C-778: one of hers whose toast is one line, as the wheat's was
		await process_frame
		var place := _toast_under(town, counter)
		var t: Rect2 = town.toast._panel.get_global_rect()
		var keys: Array = counter.shelf.find_children("*", "Control", true, false).filter(func(k: Node): return k is UiCommandButton and k.is_visible_in_tree())
		_check(place == ("over" if screen.y == 640 else "above") and not t.intersects(counter.scroll_part().get_global_rect())
			and keys.all(func(k: Control): return not k.get_global_rect().intersects(t)),
			"opened on %s, 640 high: the toast %s the band, off the grid and every key (%s, top %.0f, foot %.0f)"
			% [screen, place, t, counter.band().position.y, counter.foot()])
		town.close()
		await process_frame
	root.size = was

## C-149: the carrot-seed row reads like P0's counter_buy, buying takes the coins and fills the bag, too few coins greys Buy
## with the shortfall, and the save keeps it all. SEN-C-778 (R47; LOCK-17 reconsidered, SEN-Q-1231): carrot seeds are the
## home stall's now: its panel opens at once with no keeper and no greeting (no keeper bar, no Bag half), the name tag
## `Home Stall`, Coins and its shelf (the three starter seeds, Timber, Stone); its buys name the stall; closing it leaves.
func _buy() -> void:
	_clean()
	var store := _store_with({"crop_carrot": 3})
	var town: Control = Town.open(root, Town.HOME_STALL, store, PARCEL, DIR.path_join("met.json"), store.read().farm, 3)
	var drawn: bool = town.counter != null and town.counter.coins.value == "0"   # the save the host held, before the read
	for i in 4: await process_frame
	await create_timer(0.5).timeout   # M-04
	var counter = town.counter
	_check(drawn and counter != null and town.card == null and town.stack.has_drawer() and not town.stack.has_card(),
		"the stall: its panel at once, over the save the host held; no greeting")
	_panel_look(counter, "Home Stall", "market")
	_check(not counter.keeper_bar.visible and not counter.grid.visible and not counter._empty.visible and not counter.body.find_child("BagLabel", true, false).visible
		and counter.coins.visible, "no keeper bar (LOCK-17), no Bag half (it does not buy); Coins stay")
	var row: UiShopRow = counter.row_of("seed_carrot")
	# More than three rows show three and a half (C-238), two and a half on a screen under 700 high (SEN-C-684), and scroll
	# the rest (C-232's shelf; LOCK-15: at most four).
	_check(row != null and counter.shelf_ids() == STALL_GOODS and counter.shelf.get_child(0) == row, "five shelf rows, carrot seeds first")
	_shelf_rows(counter)
	var spec: Dictionary = row.spec()
	_check(spec.title == "Carrot Seeds" and spec.facts == ["Bag ×0", "High XP"] and spec.price.text == "9 coins" and spec.price.line == "",
		"the row (C-149#10): name, bag count, SEN-C-775's XP tag, 9 coins")
	_check(counter.row_of("seed_pumpkin") == null and counter.row_of("sapling_lemon") == null, "no seed of Jasmine's, no sapling at the stall")
	_check(row.buy != null and row.buy.is_unavailable() and row.buy.reason == "Need 9 more coins" and row.stepper == null, "no coins: Buy is grey with the shortfall")
	var had: Dictionary = store.read()
	store._save(ParcelFarm.normalize(had.farm).merged({"coins": 24}, true), int(had.farm_version))
	await town.reload()
	row = counter.row_of("seed_carrot")
	_check(counter.coins.value == "24" and row.stepper != null and row.stepper.max_value == 2 and not row.buy.is_unavailable(), "24 coins: Buy, the stepper up to 2")
	row.stepper.value = 2
	_check(counter.row_of("seed_carrot").spec().price.text == "18 coins" and counter.row_of("seed_carrot").spec().price.line == "", "the stepper's count prices the row, no working shown")
	var bought := [{}]
	counter.buy_requested.connect(func(item: String, qty: int): bought[0] = {item = item, qty = qty})
	counter.row_of("seed_carrot").buy.activated.emit()
	await process_frame
	await process_frame
	_check(bought[0] == {item = "seed_carrot", qty = 2}, "Buy reports the item and the count")
	_check(town.farm.coins == 6 and town.farm.bag.seed_carrot == 2 and counter.coins.value == "6", "buying 2: −18 coins, +2 seeds")
	_check(town.toast.current_text() == "Received Carrot Seeds ×2", "the toast says what came in")
	var bag_line: Label = counter.row_of("seed_carrot")._effect
	_check(UiMotion.rolling(bag_line), "the row's `Bag ×N` rolls up (C-211 MS-15)")
	await create_timer(0.5).timeout
	_check(bag_line.text == "Bag ×2", "…to Bag ×2")
	row = counter.row_of("seed_carrot")
	_check(row.spec().facts[0] == "Bag ×2" and row.buy.is_unavailable() and row.buy.reason == "Need 3 more coins", "6 coins: grey again, 3 short")
	var refused: Dictionary = await town.buy("seed_carrot", 1)
	_check(not refused.ok and refused.code == "NOT_ENOUGH_COINS", "the store refuses a buy it cannot pay for")
	var saved: Dictionary = store.read()
	_check(saved.farm.coins == 6 and saved.farm.bag.seed_carrot == 2 and saved.farm.bag.crop_carrot == 3, "the refused buy left the save as it was")
	var left := [false]
	town.closed.connect(func(): left[0] = true)
	counter.close_button().pressed.emit()
	for i in 3: await process_frame
	_check(left[0], "✕: the stall closes and leaves (no greeting to go back to)")
	await process_frame
	town = await _open(Town.HOME_STALL, store)
	_check(town.farm.coins == 6 and town.farm.bag.seed_carrot == 2 and town.counter.row_of("seed_carrot").spec().facts[0] == "Bag ×2",
		"coming back: the same coins and seeds")
	_check(town.step_back() and not town.stack.has_drawer(), "Back closes the stall too")
	await process_frame

## SEN-C-778 (R47): Timber and Stone at the home stall, 20 each a player day: the stepper stops at what is left, a used-up day
## is the grey `Sold out today` (a tap only shakes it; no toast, the key says it), the store refuses the 21st.
func _home_stall_limits() -> void:
	_clean()
	var store := _store_with({}, {"coins": 1000})
	var town := await _open(Town.HOME_STALL, store)
	var counter = town.counter
	var wood: UiShopRow = counter.row_of("wood")
	_check(wood.spec().title == "Timber" and wood.spec().price.text == "10 coins" and wood.stepper.max_value == 20
		and counter.row_of("stone").spec().price.text == "20 coins" and counter.row_of("stone").stepper.max_value == 20,
		"Timber 10 coins, Stone 20; the stepper stops at the day's 20 (%s)" % wood.spec().title)
	await town.buy("wood", 15)
	_check(counter.row_of("wood").stepper.max_value == 5 and town.farm.bag.wood == 15, "15 bought: 5 left today")
	await town.buy("wood", 5)
	var sold_out: UiShopRow = counter.row_of("wood")
	_check(sold_out.buy.is_unavailable() and sold_out.buy.reason == "Sold out today", "20 bought: Sold out today")
	var tap := _tap_grey(counter, sold_out)
	_check(tap.shook and not tap.flashed, "a tap on `Sold out today` shakes the key, the coins do not flash (%s)" % tap)
	var refused: Dictionary = await town.buy("wood", 1)
	_check(not refused.ok and refused.code == "DAILY_LIMIT" and town.toast.current_text() != "That didn't work.",
		"the store refuses the 21st; no toast over the key that says it (%s)" % town.toast.current_text())
	_check(store.read().farm.shop_bought == {"day": ParcelFarm.day_key(ParcelFarm.rules(), T0), "counts": {"wood": 20}} and store.read().farm.coins == 800,
		"the save: 200 coins spent, the day's 20 Timber")
	_check(not counter.row_of("stone").buy.is_unavailable(), "Stone has its own 20")
	town.close()
	await process_frame

## SEN-C-778 (R48; LOCK-15's attributes unchanged): Jasmine's shelf is the seeds from planting level 2 on, the tackle not on it
## even after the pier; she still buys. A crop's level key only shakes (C-261).
func _market_shelf() -> void:
	_clean()
	var store := _store_with({"fish_seabass": 1}, {"coins": 100, "fishing": {"gifted_at": T0}})
	var town := await _open(Town.MARKET, store)
	town.keys.trade.activated.emit()
	await process_frame
	var counter = town.counter
	_check(counter.shelf_ids() == SEEDS and counter.row_of("seed_carrot") == null and counter.row_of("rod_reed") == null and counter.row_of("wood") == null,
		"Jasmine's shelf: the seeds from level 2 on; no starter seeds, tackle, Timber or Stone (%s)" % [counter.shelf_ids()])
	_check(counter.keeper_bar.visible and counter.grid.visible and counter.sellable() == ["fish_seabass"], "her keeper bar and Bag half stay; she buys the fish")
	# C-775#43: a seed still locked by Farming shows only the level, no XP tag.
	var pumpkin: Dictionary = counter.row_of("seed_pumpkin").spec()
	_check(pumpkin.facts == ["Bag ×0"] and counter.row_of("seed_pumpkin").buy.reason == "Farming Lv5 needed",
		"Pumpkin Seeds at Farming 1: `Farming Lv5 needed`, no XP tag (%s)" % [pumpkin.facts])
	var tap := _tap_grey(counter, counter.row_of("seed_pumpkin"))
	_check(counter.row_of("seed_pumpkin").buy.reason == "Farming Lv5 needed" and tap.shook and not tap.flashed,
		"C-261: a crop's Farming level key only shakes (%s)" % tap)
	await town.sell("fish_seabass", 1)
	_check(int(town.farm.coins) == 114 and not town.farm.bag.has("fish_seabass"), "a Sea Bass sells for 14 at hers")
	town.close()
	await process_frame

## C-232: the tackle: one-off rods until owned, baits to the day's limit, the Carbon Rod and the Spinner grey below farm
## level 4. SEN-C-778 (R48; LOCK-19 reconsidered, SEN-Q-1231): sold at the pier's tackle stall, no keeper and no greeting
## (its panel `Tackle Stall`: Coins and the shelf, no Bag half).
func _tackle() -> void:
	_clean()
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	# SEN-C-775: at Fishing 13, so every rod and bait is sold (the Fishing-level keys are checked on a lower copy below).
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"rod_starter": 1, "fish_seabass": 1},
		"welcomed_at": T0, "coins": 300, "fishing": {"gifted_at": T0},
		"skills": {"xp": {"fishing": int(ParcelFarm.rules().skills.list.fishing.xp[11])}, "firsts": []}}), 3)
	var town := await _open(Town.TACKLE_STALL, store)
	var counter = town.counter
	_check(town.card == null and counter.title == "Tackle Stall" and not counter.keeper_bar.visible and not counter.grid.visible,
		"the tackle stall: no greeting, no keeper bar, no Bag half")
	_check(counter.shelf_ids() == TACKLE, "two rods and two baits")
	_shelf_rows(counter)
	var reed: UiShopRow = counter.row_of("rod_reed")
	_check(reed.spec().title == "Reed Rod" and reed.spec().price.text == "80 coins" and reed.stepper == null and not reed.buy.is_unavailable()
		and reed._gate.text == "Longer bite window", "Reed Rod: one-off, 80 coins, a longer bite window (C-232#28)")
	_check(counter.row_of("rod_carbon")._gate.text == "Longest bite window", "Carbon Rod: the longest bite window")
	var carbon: UiShopRow = counter.row_of("rod_carbon")
	_check(carbon.buy.is_unavailable() and carbon.buy.reason == "Need 300 more coins", "Carbon Rod: 600 coins, 300 short")
	_check(not counter.row_of("bait_lure").buy.is_unavailable() and counter.row_of("bait_lure")._gate.text == "More Rare fish", "Spinner Lure: more Rare fish")
	# SEN-C-775 (R40): tackle by Fishing level; at Fishing 4 the Carbon Rod, the Reed Rod and the Worms wait, the Spinner sells.
	var low: Dictionary = town.farm.duplicate(true)
	low.skills.xp.fishing = int(ParcelFarm.rules().skills.list.fishing.xp[2])
	counter.refresh(low)
	carbon = counter.row_of("rod_carbon")
	_check(carbon.buy.reason == "Fishing Lv5 needed" and counter.row_of("rod_reed").buy.reason == "Fishing Lv11 needed"
		and counter.row_of("bait_worm").buy.reason == "Fishing Lv13 needed" and not counter.row_of("bait_lure").buy.is_unavailable(),
		"Fishing 4: `Fishing Lv5 needed` / `Fishing Lv11 needed` / `Fishing Lv13 needed`, the Spinner sells")
	var tap := _tap_grey(counter, carbon)
	_check(tap.shook and not tap.flashed, "C-261: a tap on Carbon Rod's `Fishing Lv5 needed` shakes the key, the coins do not flash (%s)" % tap)
	counter.refresh(town.farm)
	var worm: UiShopRow = counter.row_of("bait_worm")
	_check(worm.spec().title == "Worm Bait" and worm.stepper != null and worm.stepper.max_value == 30 and worm._gate.text == "Faster bites",
		"Worm Bait: the stepper stops at the day's 30")
	await town.buy("rod_reed", 1)
	_check(town.farm.bag.get("rod_reed") == 1 and counter.shelf_ids() == ["rod_carbon", "bait_worm", "bait_lure"], "bought: the Reed Rod row goes")
	await town.buy("bait_worm", 20)
	_check(counter.row_of("bait_worm").stepper.max_value == 10, "20 bought: 10 left today")
	await town.buy("bait_worm", 10)
	_check(counter.row_of("bait_worm").buy.is_unavailable() and counter.row_of("bait_worm").buy.reason == "Sold out today", "30 bought: Sold out today")
	tap = _tap_grey(counter, counter.row_of("bait_worm"))
	_check(tap.shook and not tap.flashed, "C-261: a tap on `Sold out today` shakes the key, the coins do not flash (%s)" % tap)
	var refused: Dictionary = await town.buy("bait_worm", 1)
	_check(not refused.ok and refused.code == "DAILY_LIMIT", "the store refuses the 31st")
	_check(int(town.farm.coins) == 300 - 80 - 60 and town.farm.bag.get("fish_seabass") == 1, "the stall only sells: the fish stays in the bag")
	# C-261: short of coins the grey key still flashes them; a farm level's key does not, even with the coins short too.
	var poor: Dictionary = town.farm.duplicate(true)
	poor.coins = 5
	poor.bag.erase("rod_reed")
	counter.refresh(poor)
	var rod: UiShopRow = counter.row_of("rod_reed")
	tap = _tap_grey(counter, rod)
	_check(rod.buy.reason == "Need 75 more coins" and tap.shook and tap.flashed, "C-261: `Need 75 more coins` shakes the key and flashes the coins (%s)" % tap)
	poor.skills.xp.fishing = int(ParcelFarm.rules().skills.list.fishing.xp[2])
	counter.refresh(poor)
	tap = _tap_grey(counter, counter.row_of("rod_carbon"))
	_check(counter.row_of("rod_carbon").buy.reason == "Fishing Lv5 needed" and tap.shook and not tap.flashed,
		"C-261: with 5 coins `Fishing Lv5 needed` still only shakes (%s)" % tap)
	town.close()
	await process_frame

## C-238 / SEN-C-684: past three rows the shelf shows 3½, 2½ on a screen under 700 high (the tests' 360 × 640 is one).
func _shelf_rows(counter: Node) -> void:
	var short: bool = root.get_visible_rect().size.y < counter.SHORT_SCREEN
	var rows: float = counter.ROWS_SHORT if short else counter.ROWS_SHOWN
	_check(counter.short_screen() == short and counter.shelf_rows(counter.shelf_ids().size()) == rows
		and counter.shelf_scroll.custom_minimum_size.y == rows * counter.ROW_H,
		"%s rows show on a %s high screen, the rest scroll (C-238, SEN-C-684)" % [rows, root.get_visible_rect().size.y])
	_check(counter.shelf_rows(3) == 3.0 and counter.shelf_rows(2) == 2.0, "up to three rows all stand open")

## C-261: a tap on a grey shelf key: whether the key shook and whether the Coins number flashed (a new flash on it).
func _tap_grey(counter: Node, row: UiShopRow) -> Dictionary:
	var number: Label = counter.coins_label()
	var before = number.get_meta(&"_ui_flash") if number.has_meta(&"_ui_flash") else null
	row.buy.unavailable_pressed.emit(row.buy.reason)
	var after = number.get_meta(&"_ui_flash") if number.has_meta(&"_ui_flash") else null
	return {shook = row.buy.has_meta(&"_ui_shake"), flashed = after != null and after != before}

func _carpenter() -> void:
	_clean()
	var store := _store_with({"crop_carrot": 1})
	var town := await _open(Town.CARPENTER, store)
	_check(town.card.title == "Carpenter · Scott", "Scott greets")
	_arched(town.card, "Scott")
	# SEN-C-776 (R23–R26): no blueprint to take at Lv1 (the cottage, well and coop come from the start); the barn's and the
	# pen's keys wait grey for Lv3 and Lv5, Upgrade Farm leads. SEN-C-777: at most two keys, the nearest levels first: the barn's and
	# the mill's (both Lv3).
	_check(town.card.line == Town.LINES.scott_done and not town.keys.has("take") and not town.keys.has("take_coop"),
		"Lv1: nothing to take, no coop key")
	_check(town.keys.has("take_barn") and town.keys.take_barn.label == "Take Barn Blueprint" and town.keys.take_barn.reason == "Barn Blueprint · Farm Lv3"
		and town.keys.take_barn.kind == UiCommandButton.Kind.SECONDARY, "the barn's key: `Take Barn Blueprint`, grey `Barn Blueprint · Farm Lv3`")
	_check(town.keys.has("take_mill") and town.keys.take_mill.reason == "Mill Blueprint · Farm Lv3" and not town.keys.has("take_sheep_pen"),
		"the mill's key: grey `Mill Blueprint · Farm Lv3`; the pen's waits (two keys at most)")
	_grey_bar(town.keys.take_barn, "the barn key below Lv3")
	_check(town.keys.upgrade.kind == UiCommandButton.Kind.PRIMARY, "below the level Upgrade Farm is the primary key")
	town.keys.take_barn.unavailable_pressed.emit(town.keys.take_barn.reason)
	_check(town.toast.current_text() != "Barn Blueprint · Farm Lv3" and town.keys.take_barn.has_meta(&"_ui_shake"),
		"a tap on it shakes the key; the key already says why, so no repeat toast (C-185 MS-02)")
	var low: Dictionary = await town.claim_blueprint("barn")
	_check(not low.ok and low.code == "CONDITION_NOT_MET" and low.get("detail", {}).get("min_level") == 3 \
		and not store.read().farm.blueprints_claimed.has("barn"), "the store refuses below Lv3")
	town.close()
	await process_frame
	var lv3: Dictionary = store.read()
	store._save(ParcelFarm.normalize(lv3.farm).merged({"level": 3, "coins": 40}, true), int(lv3.farm_version))
	town = await _open(Town.CARPENTER, store)
	_check(town.card.line == Town.LINES.scott_give and town.keys.take_barn.reason == "" and town.keys.take_barn.kind == UiCommandButton.Kind.PRIMARY
		and town.keys.upgrade.kind == UiCommandButton.Kind.SECONDARY, "at Lv3 Scott offers the barn's: the primary key, Upgrade Farm secondary")
	town.keys.take_barn.activated.emit()
	for i in 3: await process_frame
	_check(town.farm.blueprints_claimed.has("barn") and town.farm.coins == 40 and not town.farm.bag.has("blueprint_barn"),
		"kept for good: free, nothing into the bag")
	_check(town.toast.current_text() == "Received Barn Blueprint ×1", "the gift is announced")
	_check(not town.keys.has("take_barn") and town.keys.has("take_mill") and town.keys.take_mill.reason == "" and town.keys.has("take_workbench")
		and town.card.line == Town.LINES.scott_give, "the barn's taken, the mill's next (SEN-C-777), then the workbench's (Lv4)")
	var second: Dictionary = await town.claim_blueprint("barn")
	_check(not second.ok and second.code == "BLUEPRINT_CLAIMED", "claiming again gives nothing")
	town.close()
	await process_frame
	town = await _open(Town.CARPENTER, store)
	_check(not town.keys.has("take_barn") and store.read().farm.blueprints_claimed.has("barn"), "kept after reopening")
	town.close()
	await process_frame

## SEN-C-369 (LOCK-16 review): the greeting's portrait keeps its 96 × 112 at 4 / -28 and its top is a half circle as wide
## as it is: the corners above the circle's centre are cut, the foot and the sides below it are not.
func _arched(card: Control, who: String) -> void:
	var p := card.find_child("Portrait", false, false) as TextureRect
	_check(p != null and p.size == Vector2(96, 112) and p.position == Vector2(4, -28), "%s's portrait keeps its size and place" % who)
	_check(p != null and p.material == UiNpcCard.arch_mask(), "%s's portrait is drawn through the arch mask" % who)
	_check(UiNpcCard.arch_mask().get_shader_parameter(&"box") == Vector2(96, 112), "the mask is the portrait's size")
	_check(not UiNpcCard.in_arch(Vector2(2, 2)) and not UiNpcCard.in_arch(Vector2(94, 2)) and not UiNpcCard.in_arch(Vector2(6, 20)),
		"the top corners are cut")
	_check(UiNpcCard.in_arch(Vector2(48, 0.5)) and UiNpcCard.in_arch(Vector2(48, 48)) and UiNpcCard.in_arch(Vector2(0.5, 48)),
		"the circle's top, centre and side are kept")
	_check(UiNpcCard.in_arch(Vector2(0.5, 111.5)) and UiNpcCard.in_arch(Vector2(95.5, 111.5)), "the foot's corners stay square")

## C-152: Scott's Upgrade Farm opens the sheet; Upgrade pays the next level, the sheet moves on to the one after, a toast
## names the level (and Lv3's well blueprint); short, the key shows the gap and the store refuses; kept after reopening.
## C-186 (C-185 MS-17): the level-up card replaces the toast — `Farm LvN`, what changes as `from → to`, the level's gift as
## its strip, `OK` — and the sheet keeps its level until the card closes. Run with reduced motion (no waiting on tweens).
func _upgrade() -> void:
	_clean()
	UiMotion.reduced = true
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	# SEN-C-754: Lv2 takes 5 carrots, 5 wheat and 100 coins; Lv3 6 eggs, 3 of any fish, Farming 2, Ranching 2 and 310 coins.
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"crop_carrot": 5, "crop_wheat": 5,
		"egg": 6, "fish_carp": 3}, "welcomed_at": T0, "coins": 410, "skills": {"xp": {"farming": 72, "ranching": 40}, "firsts": []}}), 3)
	var town := await _open(Town.CARPENTER, store)
	_check(town.keys.has("upgrade") and town.keys.upgrade.label == "Upgrade Farm" and not town.keys.has("take"), "Scott offers Upgrade Farm")
	_check(town.keys.upgrade.kind == UiCommandButton.Kind.PRIMARY, "alone it is the primary key")
	town.keys.upgrade.activated.emit()
	await process_frame
	var sheet = town.upgrade_sheet
	_check(sheet != null and town.stack.drawer() == sheet and sheet.title.text == "Farm Lv1 → Lv2", "the sheet opens over the greeting: Farm Lv1 → Lv2")
	_check(sheet.button.reason == "" and not sheet.find_children("*", "Label", true, false).any(func(l): return "free of Energy" in l.text),
		"enough: Upgrade can go; no footer line under it (C-152#29)")
	var asked := [false]
	sheet.upgrade_requested.connect(func(): asked[0] = true)
	Sfx.reset()
	sheet.button.activated.emit()
	_check(asked[0], "Upgrade reports")
	for i in 3: await process_frame
	_check(town.farm.level == 2 and town.farm.coins == 310 and town.farm.bag == {"egg": 6, "fish_carp": 3}, "Lv2: 100 coins, 5 carrots, 5 wheat taken")
	_check(Sfx.played.count(Sfx.LEVEL_UP) == 1, "C-691 (SEN-C-690 R3): the level-up card comes with the level-up sound, once (%s)" % [Sfx.played])
	var card: UiRewardMoment = town.level_card
	_check(card != null and card.event == "Farm Lv2" and card.primary == "OK" and card.hero != null, "the level-up card: Farm Lv2, hero_home, OK (C-185 MS-17)")
	# SEN-C-776 (R29): Lv2 opens the first land step (+30 on a median parcel), bought at Scott's.
	_check(card != null and card.rows.size() == 4 and card.rows[0].label == "Max Energy" and " → " in str(card.rows[0].value) and card.strip == ""
		and card.rows[1].label == "Land" and card.rows[1].value == "+30"
		and card.rows[2].label == "Ranching" and card.rows[3].label == "Fishing" and card.rows[3].value == "Opens",
		"what changes as `from → to`, Land +30, Ranching and Fishing open, no gift at Lv2 (%s)" % [card.rows if card != null else []])
	_check(town.toast.current_text() != "Farm Lv2", "no level toast any more: the card says it")
	_check(sheet.title.text == "Farm Lv1 → Lv2", "the sheet keeps its level while the card shows")
	# SEN-C-816 (design SEN-C-784 §3, G1): Lv2's hen goes into the bag; its toast waits for the card to go.
	_check(town.farm.get("bag_animals", {}) == {"coop": ["hen_white"]} and store.read().farm.get("bag_animals", {}) == {"coop": ["hen_white"]},
		"Lv2 gives a hen into the bag (%s)" % [town.farm.get("bag_animals", {})])
	_check(town.toast.current_text() != "Gift: Chicken added to Bag", "the gift's toast is not over the card")
	card.primary_pressed.emit()
	_check(town.level_card == null and sheet.title.text == "Farm Lv2 → Lv3" and sheet.button.reason == "", "OK closes it: the sheet moves on to Lv3")
	_check(town.toast.current_text() == "Gift: Chicken added to Bag", "then: Gift: Chicken added to Bag (%s)" % town.toast.current_text())
	await town.upgrade()
	# SEN-C-776 (R23): no well blueprint as a level reward any more.
	_check(town.farm.level == 3 and town.farm.bag == {} and town.farm.coins == 0 and town.farm.get("bag_animals", {}) == {"coop": ["hen_white"]},
		"Lv3: its price taken, nothing given (no second hen)")
	card = town.level_card
	_check(card != null and card.event == "Farm Lv3" and card.strip == "" and card.rows.size() == 3 and card.rows[1].label == "Land"
		and card.rows[1].value == "+40" and card.rows[2].label == "Cooking",
		"Lv3's card: Max Energy, Land +40 and Cooking opens, no strip (%s)" % [card.rows if card != null else []])
	_check(town.step_back() and town.level_card == null and town.upgrade_sheet == sheet, "Back closes the card first, the sheet stays")
	# C-704 (SEN-Q-1125): short of corn the key is a grey `Upgrade`, no gap written; the corn tile is amber.
	_check(sheet.title.text == "Farm Lv3 → Lv4" and sheet.button.reason == "Upgrade" and sheet.button.text == "Upgrade"
		and sheet.find_child("Need_crop_corn", true, false).state() == UiNeedTile.State.SHORT
		and sheet.find_child("Need_skill_ranching", true, false).state() == UiNeedTile.State.SHORT,
		"short for Lv4: a grey Upgrade, the corn and Ranching tiles amber")
	var toast_before: String = town.toast.current_text()
	Sfx.reset()
	sheet.button.unavailable_pressed.emit(sheet.button.reason)
	_check(town.toast.current_text() == toast_before and (UiMotion.reduced or sheet.button.has_meta(&"_ui_shake")), "a tap on the grey key shakes it, no toast (MS-02)")
	_check(Sfx.played.size() == 1 and Sfx.played[0] == Sfx.ERROR, "C-691 (SEN-C-690 U3): the grey key's shake is heard as the error, reduced motion or not (%s)" % [Sfx.played])
	var refused: Dictionary = await town.upgrade()
	_check(not refused.ok and refused.code == "NOT_ENOUGH" and store.read().farm.level == 3, "the store refuses a short upgrade, still Lv3")
	sheet.close_requested.emit()
	for i in 2: await process_frame
	_check(town.upgrade_sheet == null and town.card != null and town.keys.has("upgrade"), "closing the sheet goes back to Scott")
	town.close()
	await process_frame
	town = await _open(Town.CARPENTER, store)
	_check(town.farm.level == 3 and store.read().farm.bag == {}, "kept after reopening")
	# SEN-C-776: at Lv3 Scott offers the barn's blueprint first; Upgrade Farm stays, second.
	_check(town.keys.has("take_barn") and town.keys.upgrade.kind == UiCommandButton.Kind.SECONDARY, "beside Take Barn Blueprint, Upgrade Farm is secondary")
	town.close()
	await process_frame
	UiMotion.reduced = false

## C-186#82: the level-up card is measured and centred a frame after it joins the scene; until then nothing of it shows —
## the card, its light and the scrim all start transparent — so it never flashes at (0, 0) over a full scrim. Both motions.
func _level_card_first_frame() -> void:
	for reduced in [false, true]:
		_clean()
		UiMotion.reduced = reduced
		var store := LocalStore.new(PARCEL, DIR)
		store.now_ms = func() -> int: return T0
		var town := await _open(Town.CARPENTER, store)
		town.show_level_card(2, [{"icon": null, "label": "Max Energy", "value": "200 → 210"}])
		var layer: Control = town.get_node(^"LevelUp")
		var card: Control = layer.get_node(^"LevelCard")
		var scrim: CanvasItem = layer.get_node(^"Scrim")
		var glow: CanvasItem = layer.get_node_or_null(^"Glow")
		var tag := "reduced" if reduced else "full"
		_check(card.modulate.a == 0.0 and scrim.modulate.a == 0.0 and (glow == null or glow.modulate.a == 0.0),
			"%s: before the first frame the card, its light and the scrim are all transparent" % tag)
		await process_frame
		var place: Vector2 = Town.level_card_place(layer.size, card.size)
		_check(card.position.is_equal_approx(place) and card.position != Vector2.ZERO, "%s: then the card is in its place (%s)" % [tag, card.position])
		# C-211 (C-186#82): centred across, its middle at 42 % of the height (figure 6), above the screen's middle.
		_check(is_equal_approx(card.position.x, (layer.size.x - card.size.x) * 0.5)
			and is_equal_approx(card.position.y + card.size.y * 0.5, layer.size.y * UiTokens.SIZE_LEVEL_CARD_CENTRE_Y)
			and card.position.y + card.size.y * 0.5 < layer.size.y * 0.5 and card.position.y >= UiRewardMoment.HERO_OVER,
			"%s: centred across, its middle at %.0f %% of the height, its hero on screen (%s of %s)" % [tag,
			UiTokens.SIZE_LEVEL_CARD_CENTRE_Y * 100.0, card.get_rect(), layer.size])
		_check(card.modulate.a < 0.5 and scrim.modulate.a < 0.5, "%s: and fades in from there (card %.2f, scrim %.2f)" % [tag, card.modulate.a, scrim.modulate.a])
		# C-335: wait out the fades in game time, not a frame count (at --fixed-fps 240, 30 frames is only 125 ms). The
		# longest of them is the scrim's; a couple of frames more let tweens started a frame later land too.
		await create_timer(UiKit.secs(maxf(UiTokens.MOTION_DURATION_BASE_MS, UiTokens.MOTION_DURATION_FAST_MS))).timeout
		for i in 2: await process_frame
		_check(is_equal_approx(card.modulate.a, 1.0) and is_equal_approx(scrim.modulate.a, 1.0) and (glow == null or is_equal_approx(glow.modulate.a, 1.0)),
			"%s: card, scrim and light end fully in" % tag)
		town.close()
		await process_frame
	UiMotion.reduced = false

## SEN-C-776 (R29–R31; LOCK-16 reconsidered, owner SEN-Q-1231): Scott's `Expand Land` key (secondary, after Upgrade Farm)
## opens the land sheet: `Land 120 → 150` with the step's Timber, Stone and Coins as NEED-TILEs and Expand. Below the step's
## level the key is grey `Farm Lv2 needed` (a tap says so) and the store refuses; at the level Expand buys it (`Land +30`)
## and the sheet moves on to the next step; short of a need the key is a grey `Expand`; every step bought `Land 300`, no key.
func _expand_land() -> void:
	_clean()
	UiMotion.reduced = true
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"wood": 50, "stone": 50},
		"welcomed_at": T0, "coins": 5000}), 3)
	var town := await _open(Town.CARPENTER, store)
	_check(town.keys.has("land") and town.keys.land.label == "Expand Land" and town.keys.land.kind == UiCommandButton.Kind.SECONDARY,
		"Scott offers Expand Land, secondary")
	town.keys.land.activated.emit()
	await process_frame
	var sheet = town.land_sheet
	_check(sheet != null and town.stack.drawer() == sheet and sheet.title.text == "Land 120 → 150", "the sheet: Land 120 → 150 (%s)" % [sheet.title.text if sheet else ""])
	_check(sheet.find_child("Need_wood", true, false) != null and sheet.find_child("Need_stone", true, false) != null
		and sheet.find_child("Need_coins", true, false) != null, "its needs: Timber, Stone, Coins")
	_check(sheet.button.reason == "Farm Lv2 needed", "Lv1: grey `Farm Lv2 needed`")
	var toast_before: String = town.toast.current_text()
	sheet.button.unavailable_pressed.emit(sheet.button.reason)
	_check(sheet.button.text == "Farm Lv2 needed" and town.toast.current_text() == toast_before, "the key says why; a tap adds no toast (MS-02)")
	var low: Dictionary = await town.expand_land()
	_check(not low.ok and low.code == "CONDITION_NOT_MET" and not store.read().farm.has("land_steps"), "the store refuses below Lv2")
	sheet.close_requested.emit()
	for i in 2: await process_frame
	town.close()
	await process_frame
	var saved: Dictionary = store.read().farm
	saved.level = 2
	store._save(saved, store.read().farm_version)
	town = await _open(Town.CARPENTER, store)
	town.keys.land.activated.emit()
	await process_frame
	sheet = town.land_sheet
	_check(sheet.button.reason == "", "Lv2: Expand can go")
	sheet.button.activated.emit()
	for i in 3: await process_frame
	_check(town.farm.land_steps == 1 and town.farm.coins == 4900 and town.farm.bag == {"wood": 44, "stone": 46},
		"the step bought: 100 coins, 6 Timber, 4 Stone (%s)" % [town.farm])
	_check(town.toast.current_text() == "Land +30", "it says `Land +30`")
	_check(sheet.title.text == "Land 150 → 190" and sheet.button.reason == "Farm Lv3 needed", "the sheet moves on to Lv3's step")
	sheet.close_requested.emit()
	for i in 2: await process_frame
	town.close()
	await process_frame
	saved = store.read().farm
	saved.level = 8
	saved.coins = 50
	store._save(saved, store.read().farm_version)
	_check(_land_sheet().model(ParcelFarm.rules(), store.read().farm).reason == "Expand", "short of coins: a grey Expand")
	saved = store.read().farm
	saved.land_steps = 7
	store._save(saved, store.read().farm_version)
	var top: Dictionary = _land_sheet().model(ParcelFarm.rules(), store.read().farm)
	_check(top.top and top.title == "Land 300" and top.tiles.is_empty(), "every step bought: `Land 300`, no needs")
	UiMotion.reduced = false

func _land_sheet() -> GDScript:
	return load("res://scenes/dynamic_farm/land_sheet.gd")

## A read that fails offers Retry; Scott without a coop rule does not wait on "…" (V-122, C-59#29).
class FlakyStore extends RefCounted:
	var inner: RefCounted
	var fail := true
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary:
		if fail: return {"ok": false, "code": "NETWORK", "index": 0}
		return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary: return inner.send(base_version, commands)

## SEN-C-225: Scott's `Kitchen` key (secondary, last) opens the kitchen upgrades sheet: the spice rack, warming cabinet and
## kitchen wing in the rules' order, each with its NEED-TILEs and Buy or the first gap (cottage, level, materials, coins,
## as the server refuses); Buy builds it (table 4.3: coins, Timber and Stone taken), says `Spice Rack added`, and the card
## reads Built, also after reopening; a second buy is refused.
func _kitchen_upgrades() -> void:
	_clean()
	var Sheet: GDScript = load("res://scenes/dynamic_farm/kitchen_upgrades.gd")
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	var farm := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"blueprint_cottage": 1},
		"welcomed_at": T0, "coins": 799, "sales": 1, "blueprints_claimed": {"coop": T0}})
	var bare := farm.duplicate(true)
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.level = 2
	farm.bag = {"wood": 10, "stone": 9}
	farm.skills = {"xp": {"cooking": COOKING_10}, "firsts": []}   # SEN-C-777: the upgrades' Cooking levels met
	store._save(farm, 3)
	var town := await _open(Town.CARPENTER, store)
	var names: Array = []
	for c in town.card.content.get_children():
		if c is UiCommandButton and not c.is_queued_for_deletion(): names.append(str(c.name))
	_check(town.keys.has("kitchen") and town.keys.kitchen.label == "Kitchen" and town.keys.kitchen.kind == UiCommandButton.Kind.SECONDARY \
		and names[-2] == "Kitchen" and names.back() == "Animals", "Scott's greeting ends with the secondary Kitchen, then Animals (SEN-C-601) (%s)" % [names])
	var primaries: Array = town.keys.keys().filter(func(n): return town.keys[n].kind == UiCommandButton.Kind.PRIMARY)
	# SEN-C-776: nothing to take at Lv2 (the barn's waits for Lv3), so Upgrade Farm leads.
	_check(primaries.map(func(n): return str(n)) == ["upgrade"], "the primary key stays the one his other keys choose, Upgrade Farm here (%s)" % [primaries])
	town.keys.kitchen.activated.emit()
	for i in 4: await process_frame
	var sheet: Node = town.kitchen_sheet
	_check(is_instance_valid(sheet) and sheet.title == "Kitchen Upgrades" and town.stack.drawer() == sheet, "Kitchen opens the Kitchen Upgrades sheet")
	# SEN-C-777: the processing queue's upgrade after them (farm_upgrade_card.gd).
	_check(sheet.cards.keys() == ["spice_rack", "warming_cabinet", "extension", "queue"], "the three upgrades in the rules' order, then the queue's (%s)" % [sheet.cards.keys()])
	await create_timer(0.5).timeout   # the greeting's M-05, the panel's M-04 80 later
	# SEN-C-684: a 336-wide modal panel, `Kitchen Upgrades` on its tag, `hero_home` for a hero, ✕ for the foot's Close.
	_panel_look(sheet, "Kitchen Upgrades", "home")
	_check(sheet.find_child("Close", true, false) == sheet.close_button() and sheet.find_children("*", "UiDismissButton", true, false).is_empty(),
		"no Close at the foot: ✕ on the band")
	var inner: Rect2 = sheet.frame.get_global_rect().grow_individual(-sheet.SIDE, 0, -sheet.SIDE, 0)
	var inside: Array = sheet.cards.values().map(func(c: Control): return c.get_global_rect().position.x >= inner.position.x - 0.5 \
		and c.get_global_rect().end.x <= inner.end.x + 0.5)
	var key_in: bool = sheet.keys.spice_rack.get_global_rect().end.x <= sheet.cards.spice_rack.get_global_rect().end.x + 0.5
	_check(inside == [true, true, true, true] and key_in and sheet.frame.get_global_rect().end.x <= root.get_visible_rect().size.x + 0.5,
		"the cards and their keys stay inside the panel, the panel on the screen (%s, %s)" % [inside, sheet.frame.get_global_rect()])
	var rack: Control = sheet.cards.spice_rack
	_check((rack.find_child("Name", true, false) as Label).text == "Spice Rack" and (rack.find_child("Effect", true, false) as Label).text == "+3 recipes · better dishes",
		"the rack's card: its name and effect line (C-225#11)")
	_check((sheet.cards.warming_cabinet.find_child("Effect", true, false) as Label).text == "Stores 6 dishes"
		and (sheet.cards.extension.find_child("Effect", true, false) as Label).text == "2nd stove · +3 recipes", "the cabinet's and the wing's effect lines")
	var tiles: Array = rack.find_child("Needs", true, false).get_children().map(func(t): return str(t.name))
	_check(tiles == ["Need_wood", "Need_stone", "Need_coins"], "the rack needs Timber, Stone and Coins as NEED-TILEs (%s)" % [tiles])
	# SEN-C-777: the cabinet from farm Lv3 (and Cooking 6), the wing from Lv8 (and Cooking 10).
	_check(sheet.keys.spice_rack.reason == "Farm Lv3 needed" and sheet.keys.warming_cabinet.reason == "Farm Lv3 needed"
		and sheet.keys.extension.reason == "Farm Lv8 needed" and sheet.keys.queue.reason == "Farm Lv10 needed", "at Lv2 each key reads the level it needs")
	sheet.keys.spice_rack.unavailable_pressed.emit(sheet.keys.spice_rack.reason)
	_check(sheet.keys.spice_rack.has_meta(&"_ui_shake") and town.toast.current_text() != "Farm Lv3 needed", "a grey key shakes, no repeat toast (MS-02)")
	# C-704 (SEN-Q-1125): short of materials or coins the key is a grey `Buy`, no gap written (the amber tile shows it).
	var probe := farm.duplicate(true)
	probe.level = 3
	_check(Sheet.model(ParcelFarm.rules(), probe)[0].reason == "Buy", "Lv3, one Stone short: a grey `Buy`")
	probe.bag.stone = 10
	_check(Sheet.model(ParcelFarm.rules(), probe)[0].reason == "Buy", "the materials there, a coin short: a grey `Buy`")
	_check(Sheet.model(ParcelFarm.rules(), bare)[0].reason == "Cottage needed", "no cottage: `Cottage needed`")
	probe.coins = 800
	_check(Sheet.model(ParcelFarm.rules(), probe)[0].reason == "", "everything there: Buy")
	town.close()
	await process_frame
	probe.coins = 900
	store._save(probe, store.read().farm_version)
	town = await _open(Town.CARPENTER, store)
	town.open_kitchen()
	for i in 4: await process_frame
	sheet = town.kitchen_sheet
	_check(sheet.keys.spice_rack.reason == "" and sheet.keys.spice_rack.label == "Buy", "Lv3 with 800 coins, 10 Timber and 10 Stone: Buy")
	sheet.keys.spice_rack.activated.emit()
	for i in 3: await process_frame
	_check(town.farm.coins == 100 and not town.farm.bag.has("wood") and not town.farm.bag.has("stone")
		and town.farm.kitchen.upgrades.has("spice_rack"), "800 coins, 10 Timber and 10 Stone taken; the spice rack is in the kitchen")
	_check(town.toast.current_text() == "Spice Rack added", "the purchase is announced: Spice Rack added")
	_toast_under(town, town.kitchen_sheet)
	sheet = town.kitchen_sheet
	_check(not sheet.keys.has("spice_rack") and sheet.cards.spice_rack.find_child("Built", true, false) != null, "the card reads Built, no key")
	var again: Dictionary = await town.buy_upgrade("spice_rack")
	_check(not again.ok and again.code == "ALREADY_BUILT" and store.read().farm.coins == 100, "buying it again is refused, nothing taken")
	town.close()
	await process_frame
	town = await _open(Town.CARPENTER, store)
	town.open_kitchen()
	for i in 4: await process_frame
	_check(town.kitchen_sheet.cards.spice_rack.find_child("Built", true, false) != null and store.read().farm.kitchen.upgrades.has("spice_rack"),
		"kept after reopening")
	town.close()
	await process_frame

## C-704 (SEN-C-701 design v2 §2–4, owner SEN-Q-1125): Scott's Kitchen Upgrades cards are HAND-IN rows — the key top
## right beside the name and effect line, the tiles under them in four equal columns across the card, each centred in its
## column, a name too wide for its column on its own line; `Built` top right; a gate on the key, short of materials or
## coins a grey `Buy` whose tap shakes it and flashes the first short tile amber, no toast. Beside the longest gate
## (`Farm Lv5 needed`) the effect line keeps its one line (V-2536 ③). Upgrade Farm: its L tiles in four equal columns
## across the page, `Coins 640/600` folded; a grey `Upgrade`'s tap flashes the short tile amber.
func _hand_in_rows() -> void:
	_clean()
	UiMotion.reduced = true
	var was := root.size
	root.size = Vector2i(360, 800)   # the phone's portrait logical width: the upgrade page's 328 (82 a column)
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	var farm := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"blueprint_cottage": 1},
		"welcomed_at": T0, "coins": 640, "sales": 1, "blueprints_claimed": {"coop": T0}})
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], T0).state
	farm.level = 3
	farm.bag = {"wood": 14, "stone": 6}
	farm.skills = {"xp": {"cooking": COOKING_10}, "firsts": []}   # SEN-C-777: the upgrades' Cooking levels met
	if not farm.get("kitchen") is Dictionary: farm["kitchen"] = {}
	farm.kitchen["upgrades"] = {"spice_rack": T0}
	store._save(farm, 3)
	var town := await _open(Town.CARPENTER, store)
	town.open_kitchen()
	await create_timer(0.3).timeout
	for i in 4: await process_frame
	var sheet: Node = town.kitchen_sheet
	var rack: Control = sheet.cards.spice_rack
	var built := rack.find_child("Built", true, false) as Control
	var rack_lines := rack.find_child("Lines", true, false) as Control
	_check(built != null and built.get_global_rect().position.x > rack_lines.get_global_rect().end.x and rack.find_child("Needs", true, false) == null,
		"built: `Built` top right beside the lines, no tiles")
	for id in ["warming_cabinet", "extension"]:
		var card: Control = sheet.cards[id]
		var key: UiCommandButton = sheet.keys[id]
		var lines := card.find_child("Lines", true, false) as Control
		var grid := card.find_child("Needs", true, false) as UiNeedGrid
		var kr := key.get_global_rect()
		var cr := card.get_global_rect()
		var lr := lines.get_global_rect()
		var gr := grid.get_global_rect()
		var tiles := grid.tiles()
		var centred: bool = range(tiles.size()).all(func(i: int) -> bool:
			return absf(tiles[i].position.x + tiles[i].size.x * 0.5 - grid.column_width() * (i + 0.5)) < 1.0 and tiles[i].size.x <= grid.column_width())
		_check(kr.end.x <= cr.end.x - 9.0 and kr.end.x >= cr.end.x - 12.0 and kr.position.x >= lr.end.x + 7.0 and kr.end.y <= gr.position.y
			and absf(kr.get_center().y - lr.get_center().y) < 1.5 and kr.size.x >= 104.0,
			"%s: the key top right, centred beside the lines, above the tiles (key %s lines %s card %s)" % [id, kr, lr, cr])
		_check(grid.column_count() == 4 and absf(gr.size.x - (cr.size.x - 20.0)) <= 2.0 and centred
			and tiles.all(func(t): return is_equal_approx(t.position.y, tiles[0].position.y)),
			"%s: Timber, Stone and Coins in four equal columns across the card, centred, top-aligned (%s)" % [id, gr])
		_check((grid.find_child("Need_coins", false, false) as UiNeedTile).stacked(), "%s: `Coins 640/…` folds its name in a 73 column" % id)
		# C-707: SEN-C-701 design v2's row height, which the Animals card now matches.
		_check(is_equal_approx(cr.size.y, 144.0), "%s: the card is 144 high (%s)" % [id, cr.size])
	var wing_effect := sheet.cards.extension.find_child("Effect", true, false) as Label
	var cab_name := sheet.cards.warming_cabinet.find_child("Name", true, false) as Label
	_check(sheet.keys.extension.text == "Farm Lv8 needed" and wing_effect.get_line_count() == 1 and cab_name.get_line_count() == 1
		and sheet.keys.extension.size.x <= 108.0,
		"V-2536 ③: beside `Farm Lv8 needed` (narrow padding, %.0f wide) the wing's effect line and `Warming Cabinet` keep one line" % sheet.keys.extension.size.x)
	town.close()
	await process_frame
	farm.level = 8   # SEN-C-777: the wing's farm level
	store._save(farm, int(store.read().farm_version) + 1)
	town = await _open(Town.CARPENTER, store)
	town.open_kitchen()
	await create_timer(0.3).timeout
	for i in 4: await process_frame
	sheet = town.kitchen_sheet
	var cab: UiCommandButton = sheet.keys.warming_cabinet
	var cab_tiles: Array = sheet.cards.warming_cabinet.find_child("Needs", true, false).tiles()
	_check(cab.is_unavailable() and cab.text == "Buy" and cab.reason == "Buy" and sheet.keys.extension.text == "Buy",
		"Lv8, short of Timber, Stone and coins: a grey `Buy`, no gap written")
	var toast_before: String = town.toast.current_text()
	cab.pressed.emit()
	_check(cab_tiles[0].modulate == UiTokens.COLOR_AMBER and cab_tiles[1].modulate == Color.WHITE and town.toast.current_text() == toast_before
		and store.read().farm.coins == 640, "a tap on the grey Buy flashes the first short tile (Timber) amber, no toast, nothing sent")
	town.close()
	await process_frame
	# Upgrade Farm, Lv1 → Lv2 (5 carrots, 5 wheat, 100 coins): carrots short (SEN-C-754).
	farm.bag = {"crop_carrot": 2, "crop_wheat": 5}
	store._save(farm.merged({"level": 1}, true), int(store.read().farm_version) + 1)
	town = await _open(Town.CARPENTER, store)
	town.open_upgrade()
	await create_timer(0.3).timeout
	for i in 4: await process_frame
	var up = town.upgrade_sheet
	var grid: UiNeedGrid = up._tiles
	var tiles := grid.tiles()
	var mid := func(i: int) -> float: return tiles[i].position.x + tiles[i].size.x * 0.5
	_check(grid.column_count() == 4 and is_equal_approx(grid.size.x, 328.0) and tiles.size() == 3
		and range(3).all(func(i: int) -> bool: return absf(mid.call(i) - grid.column_width() * (i + 0.5)) < 1.0)
		and tiles.all(func(t): return (t as UiNeedTile).size_class == UiNeedTile.Size.L),
		"upgrade: its L tiles in four equal columns across the page (%.0f each)" % grid.column_width())
	_check(not tiles[0].stacked() and tiles[2].item_name == "Coins" and tiles[2].stacked(), "upgrade: `Carrot 2/5` one line, `Coins 640/100` folded (%s)" % [tiles.map(func(t): return [t.item_name, t.have, t.need, t.size.x, t.stacked()]) + [grid.size.x]])
	_check(up.button.text == "Upgrade" and up.button.is_unavailable() and up.button.size.x > grid.size.x - 1.0, "upgrade: a grey Upgrade, the page's full-width key")
	toast_before = town.toast.current_text()
	up.button.pressed.emit()
	_check(tiles[0].modulate == UiTokens.COLOR_AMBER and town.toast.current_text() == toast_before, "upgrade: a tap flashes the short carrot tile amber, no toast")
	town.close()
	await process_frame
	root.size = was

func _failures() -> void:
	_clean()
	var flaky := FlakyStore.new(_store_with({"crop_carrot": 1}))
	var town := await _open(Town.MARKET, flaky)
	_check(town.card.line == Town.LINES.unreachable and town.keys.has("retry") and not town.keys.has("trade"), "a failed read says so and offers Retry")
	flaky.fail = false
	town.keys.retry.activated.emit()
	for i in 3: await process_frame
	_check(town.keys.has("trade") and not town.keys.has("retry") and town.farm.bag.crop_carrot == 1, "Retry reads the farm")
	town.close()
	await process_frame
	var eco: Dictionary = ParcelFarm.rules().economy
	var blueprints: Dictionary = eco.blueprints
	eco.blueprints = {}
	town = await _open(Town.CARPENTER, _store_with({}))
	_check(town.card.line == Town.LINES.scott_none and not town.keys.has("take_barn"), "no blueprint rules: Scott says a line, no key")
	eco.blueprints = blueprints
	town.close()
	await process_frame

## C-115: the map no longer opens Jasmine and Scott over itself; its Washington Square pin (town_entry.gd) opens the 3D room
## where they stand (test_parcel_outpost.gd, test_claim_controller.gd). Without a home nothing opens.
func _entries() -> void:
	for own in [false, true]:
		ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", own)
		var map: Control = (load("res://scenes/dynamic_farm/dynamic_farm_map.tscn") as PackedScene).instantiate()
		root.add_child(map)
		await process_frame
		_check(not map.find_children("*", "Button", true, false).any(func(b): return b.text in ["Market", "Carpenter"]),
			"no Market or Carpenter button on the map with own_farm=%s" % own)
		_check(map._entry != null and not map._entry.visible, "the Washington Square pin waits for the map (own_farm=%s)" % own)
		# C-145 (C-115#62): the pin shows "Washington Square" whole, wider than a pin's usual 96 px name; same copy.
		var whole := UiMapDestination.label_size_for(map._entry.SHORT, false, 4096.0)
		_check(map._entry.pin.text == "Washington Square" and whole.x > UiMapDestination.SHORT_MAX_W and whole.x <= map._entry.NAME_MAX_W
			and map._entry.pin.label_size() == whole, "the Washington Square pin's name is not cut (own_farm=%s)" % own)
		map._open_town()
		_check(not map._opening and map.find_children("*", "ParcelTown", true, false).is_empty(), "nothing opens without a home")
		map.queue_free()
		await process_frame
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", null)

## C-197: the shipped seed aid, malformed ones refused as the server refuses them, and the shared cases.
func _seed_aid_rules() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.seed_aid == {"item": "seed_carrot", "amount": 3}, "seed aid: 3 carrot seeds (SEN-Q-281)")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(aid: Variant) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		copy.seed_aid = aid
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call({"item": "seed_carrot", "amount": 3}), "seed aid: the shipped one parses")
	_check(bad.call({"item": "seed_carrot", "amount": 0}) and bad.call({"item": "seed_carrot", "amount": 100}), "seed aid: 1–99 seeds")
	_check(bad.call({"item": "egg", "amount": 3}), "seed aid: only a crop's seed")
	_check(bad.call([]), "seed aid: malformed refused")
	var unsold: Dictionary = raw.duplicate(true)
	unsold.economy.buy_prices = {}
	_check(ParcelFarm.parse_rules(unsold).is_empty(), "seed aid: a seed Jasmine does not sell is refused (no price to say \"no coins\")")
	var none: Dictionary = raw.duplicate(true)
	none.erase("seed_aid")
	var without := ParcelFarm.parse_rules(none)
	_check(not without.is_empty() and without.seed_aid.is_empty(), "seed aid: rules without it parse, no aid")
	_check(ParcelFarm.apply(without, _broke(), [{"type": "claim_seed_aid"}], T0).code == "NO_SEED_AID", "seed aid: without it, refused")
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/seed_aid_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 12, "seed aid cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "bag": r.state.bag, "coins": r.state.coins, "seed_aid_day": r.state.seed_aid_day} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "seed aid case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "seed aid case '%s': the input save is untouched" % c.name)
	var given := ParcelFarm.apply(rules, _broke(), [{"type": "claim_seed_aid"}], T0)
	var reread := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(given.state)))
	_check(reread.seed_aid_day == ParcelFarm.day_key(rules, T0), "seed aid: the day reads back from the save")
	_check(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {}, "welcomed_at": T0}).seed_aid_day == null,
		"seed aid: a save from before it reads as never given")

## C-197: opening Jasmine with no coins, no seeds and no crops gives 3 carrot seeds once a player day: her greeting line
## says so, the toast names them, Trade stays the one key; the second visit that day gives nothing.
func _seed_aid() -> void:
	_clean()
	var store := _store_with({"hoe_starter": 1, "wood": 2})
	var town := await _open(Town.MARKET, store)
	for i in 4: await process_frame
	var farm: Dictionary = store.read().farm
	_check(farm.bag.get("seed_carrot", 0) == 3 and farm.seed_aid_day == ParcelFarm.day_key(ParcelFarm.rules(), T0),
		"broke at Jasmine's: 3 carrot seeds go into the bag and the day is saved")
	_check(town.card.line == "Out of coins and seeds? Here are 3 Carrot Seeds, on me.", "her line says so (%s)" % town.card.line)
	_check(town.toast.current_text() == "Received Carrot Seeds ×3", "the toast names the seeds (%s)" % town.toast.current_text())
	_check(town.toast.label().get_global_rect().end.y <= town.card_top() - 4.0 and town.card_top() <= town.card.line_label().get_global_rect().position.y,
		"C-186#9: the toast sits over the greeting card, clear of her line, portrait and name (q(16), C-185 §3.5)")
	# SEN-C-629 (LOCK-16 复议, SEN-Q-976): the Coffee's secondary key under it is the one other key.
	_check(town.keys.size() == 2 and town.keys.has("trade") and town.keys.has("coffee") and town.keys.trade.text == "Trade" and town.keys.trade.kind == UiCommandButton.Kind.PRIMARY
		and town.keys.coffee.kind == UiCommandButton.Kind.SECONDARY, "Trade is still her one primary key (LOCK-16), the Coffee under it (%s)" % [town.keys.keys()])
	town.close()
	await process_frame
	# Seeds sown and broke again the same player day: nothing more, her usual greeting.
	var saved: Dictionary = store.read()
	var sown: Dictionary = saved.farm.duplicate(true)
	sown.bag.erase("seed_carrot")
	store._save(sown, int(saved.farm_version))
	town = await _open(Town.MARKET, store)
	for i in 4: await process_frame
	_check(not store.read().farm.bag.has("seed_carrot") and town.card.line == Town.LINES.hello, "the same day: no second gift, her usual hello")
	town.close()
	await process_frame
	# The next player day (4 am Pacific) it comes again.
	store.now_ms = func() -> int: return ParcelFarm.next_rollover(ParcelFarm.rules(), T0)
	town = await _open(Town.MARKET, store)
	for i in 4: await process_frame
	_check(store.read().farm.bag.get("seed_carrot", 0) == 3, "the next player day: 3 more")
	town.close()
	await process_frame
	# Not broke (a carrot to sell): nothing is asked, nothing is given.
	_clean()
	store = _store_with({"crop_carrot": 1})
	town = await _open(Town.MARKET, store)
	for i in 4: await process_frame
	_check(not store.read().farm.bag.has("seed_carrot") and store.read().farm.seed_aid_day == null and town.aid_given.is_empty(),
		"with a carrot in the bag Jasmine gives nothing")
	town.close()
	await process_frame
	_clean()

func _broke() -> Dictionary:
	return ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"hoe_starter": 1}, "welcomed_at": T0})

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v

func _portraits() -> void:
	Town.npc(Town.MARKET)
	Town.npc(Town.CARPENTER)
	_check(Portraits._slots("parcel:jasmine") == Town.NPCS.market.slots, "Jasmine's look is registered for her portrait")
	var finn: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/p0/outpost_npcs.json")).npcs.finn.slots
	_check(Portraits._slots("npc:finn") == finn, "P0 keepers keep their own looks")
	var parts := {}
	for p: Dictionary in JSON.parse_string(FileAccess.get_file_as_string("res://assets/avatar/parts_manifest.json")).parts: parts[p.id] = p.slot
	var npc_only: Array = JSON.parse_string(FileAccess.get_file_as_string("res://assets/avatar/npc_only.json")).npc_only
	var others: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/p0/outpost_npcs.json")).npcs
	for role in Town.NPCS:
		var slots: Dictionary = Town.NPCS[role].slots
		for slot: String in slots:
			_check(parts.get(slots[slot]) == slot, "%s wears an existing %s part" % [role, slot])
			_check(not npc_only.has(slots[slot]), "%s wears no other keeper's own part" % role)
		for other: Dictionary in others.values():
			_check(not (other.slots.get("hairHat") == slots.hairHat and other.slots.get("cloth") == slots.cloth), "%s does not look like %s" % [role, other.name])
