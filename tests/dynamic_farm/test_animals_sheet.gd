extends SceneTree
## SEN-C-601: Scott's Animals key and sheet (design SEN-C-599 D-1624, owner SEN-Q-959; copy SEN-C-599#19 / #40; in-flight
## and refusal rules SEN-C-599#45), and `buy_animal` on the client:
## - the rules' `livestock.buy` read as the server reads it (SEN-C-600, owner SEN-Q-957: 6 hens, 4 cows, 8 sheep);
## - the client against the server on the shared cases (fixtures/animal_buy_cases.json, also run by
##   server/test/parcels/livestock_buy.test.ts);
## - his greeting: `Animals`, secondary, last, after Kitchen (also when the rules have no kitchen upgrades), the other
##   keys and their order as before;
## - the sheet: Chicken, Cow, Sheep always, a house not built a grey row (`Coop needed`), its keys' gaps in the server's
##   order (needed → full → feed → coins), the price as NEED-TILEs;
## - SEN-C-816 (design SEN-C-784 v5 §3, LOCK-16 reconsidered): a bought animal goes into the bag (`Chicken added to Bag`), the
##   count is every one of the kind (houses and bag) over the quota, `Max reached` at the quota, a full house no gate;
## - Buy: every key still while it is out, the answer redraws the sheet, `Chicken added to Bag`; a refusal from a changed save says
##   nothing and shows the grey key; a failed send says `Couldn't buy. Try again.` and takes nothing;
## - the farm draws a bought animal in its house (ParcelLivestock redraws a yard whose herd grew);
## - SEN-C-655: in 简体中文 under a UI that translates, the key, the sheet and its toasts read PM's final copy (the short
##   words stay English elsewhere); under the dynamic farm's root, which does not translate, they stay English.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_animals_sheet.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const LivestockScene = preload("res://scenes/dynamic_farm/parcel_livestock.gd")
## Loaded at run time: these use autoloads (Avatar, Localization), which a preload here would compile before.
var Town: GDScript
var Sheet: GDScript
const T0 := 1795406400000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_animals_sheet_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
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
	Sheet = load("res://scenes/dynamic_farm/animals_sheet.gd")
	_clean()
	_rules()
	_shared_cases()
	_model()
	await _greeting()
	await _sheet_rows()
	await _buy()
	await _refusals()
	await _short_screen_toasts()
	await _chinese()
	_farm_draws_it()
	_clean()
	DirAccess.remove_absolute(DIR)
	print("ANIMALS_SHEET checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

# ---------------------------------------------------------------- saves
func _coop(animals: Array) -> Dictionary:
	return {"id": 1, "type": "coop", "model": "chicken_yard", "x": 20, "y": 20, "width": 7, "depth": 5, "rotation": 1,
		"built_at": T0 - 60000, "animals": animals}

func _barn(animals: Array) -> Dictionary:
	return {"id": 2, "type": "barn", "model": "cow_barn", "x": 30, "y": 20, "width": 11, "depth": 6, "rotation": 0,
		"built_at": T0 - 60000, "animals": animals, "cutouts": [[0, 0, 2, 2]]}

func _pen(animals: Array) -> Dictionary:
	return {"id": 3, "type": "sheep_pen", "model": "sheep_pen", "x": 20, "y": 30, "width": 6, "depth": 6, "rotation": 0,
		"built_at": T0 - 60000, "animals": animals}

## SEN-C-775: at farm Lv15 and Ranching 15 by default, so no animal waits for a level (the gates have their own checks).
func _farm(buildings: Array, bag: Dictionary, coins: int, level := 15, ranching := 15) -> Dictionary:
	var xp := 0 if ranching <= 1 else int(ParcelFarm.rules().skills.list.ranching.xp[ranching - 2])
	return ParcelFarm.normalize({"v": 1, "buildings": buildings, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag,
		"welcomed_at": T0 - 86400000, "coins": coins, "sales": 3, "gathered": {}, "blueprints_claimed": {"coop": T0 - 3600000},
		"energy": {"value": 200, "at": T0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": level, "requests_done": 15,
		"skills": {"xp": {"ranching": xp}, "firsts": []}})

func _store(farm: Dictionary) -> RefCounted:
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	store._save(farm, 3)
	return store

func _open(store: RefCounted) -> Control:
	var town: Control = Town.open(root, Town.CARPENTER, store, PARCEL, DIR.path_join("met.json"))
	for i in 4: await process_frame
	return town

func _open_sheet(store: RefCounted) -> Control:
	var town := await _open(store)
	town.keys.animals.activated.emit()
	for i in 4: await process_frame
	return town

func _key_names(town: Control) -> Array:
	var names: Array = []
	for c in town.card.content.get_children():
		if c is UiCommandButton and not c.is_queued_for_deletion(): names.append(str(c.name))
	return names

static func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	return v

# ---------------------------------------------------------------- rules
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var coop: Dictionary = rules.buildings.coop.livestock
	var barn: Dictionary = rules.buildings.barn.livestock
	var pen: Dictionary = rules.buildings.sheep_pen.livestock
	# SEN-C-775 (R15): the coop brings its hen, the barn and the pen go down empty, their first animal bought (200, 100 coins).
	_check(coop.animals == ["hen_white"] and barn.animals == [] and pen.animals == [] and barn.buy.first == {"coins": 200, "feed": 0}
		and pen.buy.first == {"coins": 100, "feed": 0}, "a new coop brings one hen (SEN-C-600), a barn and a pen none (SEN-C-775)")
	# SEN-C-795: a Lv1 building holds the Q-957 numbers (`capacity`), a Lv3 one buy.max.
	_check(coop.capacity == 6 and barn.capacity == 4 and pen.capacity == 8, "a Lv1 building holds 6 hens, 4 cows, 8 sheep (SEN-Q-957)")
	_check(coop.buy.max == 14 and barn.buy.max == 8 and pen.buy.max == 16, "most animals (a Lv3 building): 14 hens, 8 cows, 16 sheep (SEN-C-795)")
	# SEN-C-825 (R15, C-748 final §7): from the 2nd one in batches, their coins R15's, the feed Q-957's per head times the batch.
	_check(coop.buy.batches == [{"to": 3, "coins": 140, "feed": 10, "ranching": 1}, {"to": 6, "coins": 360, "feed": 15, "ranching": 3},
		{"to": 10, "coins": 720, "feed": 20, "ranching": 10}, {"to": 14, "coins": 1000, "feed": 20, "ranching": 15}],
		"hens 2–3 140, 4–6 360, 7–10 720, 11–14 1,000 coins, 5 carrots a head (R15)")
	_check(barn.buy.batches == [{"to": 4, "coins": 900, "feed": 30, "ranching": 5}, {"to": 6, "coins": 1000, "feed": 20, "ranching": 12},
		{"to": 8, "coins": 1200, "feed": 20, "ranching": 15}], "cows 2–4 900, 5–6 1,000, 7–8 1,200 coins, 10 corn a head (R15)")
	_check(pen.buy.batches == [{"to": 8, "coins": 1330, "feed": 42, "ranching": 8}, {"to": 12, "coins": 1600, "feed": 24, "ranching": 14},
		{"to": 16, "coins": 2000, "feed": 24, "ranching": 15}], "sheep 2–8 1,330, 9–12 1,600, 13–16 2,000 coins, 6 Wild Herb a head (R15)")
	_check(coop.buy.animals == ["hen_brown", "hen_white"] and barn.buy.animals == ["cow"], "the bought hens' looks; cows' (SEN-C-775: the barn brings none)")
	_check(ParcelFarm.next_animals(coop, 1) == {"count": 2, "coins": 140, "feed": 10, "animals": ["hen_brown", "hen_white"], "ranching": 1}
		and ParcelFarm.next_animals(coop, 6) == {"count": 4, "coins": 720, "feed": 20, "animals": ["hen_white", "hen_brown", "hen_white", "hen_brown"], "ranching": 10}
		and ParcelFarm.next_animals(coop, 14).is_empty()
		and ParcelFarm.next_animals(barn, 1) == {"count": 3, "coins": 900, "feed": 30, "animals": ["cow", "cow", "cow"], "ranching": 5}
		and ParcelFarm.next_animals(barn, 0) == {"count": 1, "coins": 200, "feed": 0, "animals": ["cow"], "ranching": 3},
		"the next batch's size, price, looks and Ranching level, none at the quota")
	# An old save bought one at a time can stand inside a batch: the rest of it at its share (the server's).
	_check(ParcelFarm.next_animals(coop, 2) == {"count": 1, "coins": 70, "feed": 5, "animals": ["hen_white"], "ranching": 1}
		and ParcelFarm.next_animals(coop, 4) == {"count": 2, "coins": 240, "feed": 10, "animals": ["hen_white", "hen_brown"], "ranching": 3}
		and ParcelFarm.next_animals(pen, 3).coins == 950 and ParcelFarm.next_animals(pen, 3).feed == 30, "inside a batch: the rest of it at its share")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(buy: Variant) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		copy.buildings.coop.livestock.buy = buy
		# SEN-C-795's capacity and levels (up to buy.max) left out, so only the buy rule is judged (as the server test's).
		copy.buildings.coop.livestock.erase("capacity")
		copy.buildings.coop.livestock.erase("levels")
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call(raw.buildings.coop.livestock.buy), "the shipped buy parses")
	var b := func(to: int, coins := 1, feed := 1) -> Dictionary: return {"to": to, "coins": coins, "feed": feed}
	_check(not bad.call({"max": 1, "batches": []}) and not bad.call({"max": 3, "batches": [b.call(2), b.call(3)]}), "one a batch, or none for a quota of one")
	_check(bad.call({"max": 3, "batches": [b.call(2)]}) and bad.call({"max": 3, "batches": [b.call(2), b.call(4)]})
		and bad.call({"max": 3, "batches": [b.call(3), b.call(3)]}) and bad.call({"max": 3, "batches": [b.call(1), b.call(3)]}),
		"batches end at max, growing from the 2nd (as the server's)")
	_check(bad.call({"max": 17, "batches": [b.call(17)]}) and bad.call({"max": 0, "batches": []}), "max within 1–16")
	_check(bad.call({"max": 2, "batches": [b.call(2, -1)]}) and bad.call({"max": 2, "batches": [b.call(2, 1, 1000)]}),
		"coins 0–100000, feed 0–999")
	_check(bad.call({"max": 2, "batches": [b.call(2)], "animals": []}) and bad.call([]) and bad.call({"max": 2, "prices": [{"coins": 1, "feed": 1}]}),
		"malformed refused; SEN-C-795's per-head prices are gone")
	var none: Dictionary = raw.duplicate(true)
	none.buildings.coop.livestock.erase("buy")
	var without := ParcelFarm.parse_rules(none)
	_check(not without.is_empty() and ParcelFarm.apply(without, _farm([_coop(["hen_white"])], {"crop_carrot": 9}, 999),
		[{"type": "buy_animal", "building": 1}], T0).code == "NOT_FOR_SALE", "rules without buy: NOT_FOR_SALE")
	_check(ParcelFarm.apply(rules, _farm([], {}, 0), [{"type": "buy_animal", "building": 0}], T0).code == "SCHEMA"
		and ParcelFarm.apply(rules, _farm([], {}, 0), [{"type": "buy_animal"}], T0).code == "SCHEMA", "a building id is required (SCHEMA)")

func _shared_cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/animal_buy_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 15, "buy cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "drops": r.state.drops, "drop_seq": r.state.drop_seq, "bag": r.state.bag,
			"energy": r.state.energy, "coins": r.state.coins, "bag_animals": r.state.get("bag_animals", {})} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "buy case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "buy case '%s': the input save is untouched" % c.name)

# ---------------------------------------------------------------- the sheet's model
func _model() -> void:
	var rules := ParcelFarm.rules()
	var bare: Array = Sheet.model(rules, _farm([], {}, 640))
	_check(bare.map(func(e): return e.name) == ["Chicken", "Cow", "Sheep"], "three rows, Chicken, Cow, Sheep, with no house built")
	var bare_ok: bool = bare.all(func(e): return e.tiles.is_empty() and not e.built)
	_check(bare.map(func(e): return e.reason) == ["Coop needed", "Barn needed", "Sheep Pen needed"] and bare_ok,
		"no house: `Coop needed` / `Barn needed` / `Sheep Pen needed`, no price")
	var rows: Array = Sheet.model(rules, _farm([_coop(["hen_white"]), _barn(["cow"]), _pen(["sheep"])],
		{"crop_carrot": 12, "crop_corn": 9, "wild_herb": 42}, 2500))
	_check(rows.map(func(e): return [e.count, e.max]) == [[1, 14], [1, 8], [1, 16]], "counts over the quota (buy.max, SEN-C-795's numbers): 1/14, 1/8, 1/16")
	# SEN-C-825 (R15): the tiles are the next batch's: the 2nd–3rd hens, the 2nd–4th cows, the 2nd–8th sheep.
	_check(rows.map(func(e): return e.batch) == [2, 3, 7], "the next Buy gets 2 hens, 3 cows, 7 sheep")
	_check(rows[0].tiles == [{"id": "crop_carrot", "name": "Carrot", "have": 12, "need": 10}, {"id": "coins", "name": "Coins", "have": 2500, "need": 140}],
		"the hens' price: Carrot 12/10, Coins 2500/140")
	_check(rows[1].tiles[0].name == "Corn" and rows[1].tiles[0].need == 30 and rows[1].tiles[1].need == 900, "the cows': Corn …/30, Coins …/900")
	_check(rows[2].tiles[0].name == "Wild Herb" and rows[2].tiles[0].need == 42 and rows[2].tiles[1].need == 1330,
		"the sheep's feed reads Wild Herb (SEN-C-599#40), the 2nd–8th 42 and 1,330")
	# C-704 (SEN-Q-1125): short of feed or coins the key is a grey `Buy`, no gap written (the amber tile shows it).
	_check(rows.map(func(e): return e.reason) == ["", "Buy", ""], "Buy, or the feed short: a grey `Buy`")
	var short: Array = Sheet.model(rules, _farm([_coop(["hen_white", "hen_brown"]), _barn(["cow"]), _pen(["sheep"])],
		{"crop_carrot": 2, "crop_corn": 10, "wild_herb": 3}, 180))
	_check(short.map(func(e): return e.reason) == ["Buy", "Buy", "Buy"] and short[1].tiles[1].have < short[1].tiles[1].need,
		"feed or coins short: a grey `Buy` each, the tiles show what is short")
	var six := ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"]
	var full: Array = Sheet.model(rules, _farm([_coop(six)], {}, 0).merged({"bag_animals": {"coop": six + ["hen_white", "hen_brown"]}}, true))
	_check(full[0].reason == "Max reached" and full[0].tiles.is_empty() and full[0].count == 14, "six hens in the coop, eight in the bag: `Max reached`, no price, 14/14")
	var lv1_full: Array = Sheet.model(rules, _farm([_coop(six)], {"crop_carrot": 20}, 800))
	_check(lv1_full[0].reason == "" and lv1_full[0].count == 6 and lv1_full[0].batch == 4 and lv1_full[0].tiles[1].need == 720,
		"a full Lv1 coop under the quota still sells the 7th–10th (into the bag), 6/14")
	# SEN-C-825: the quota is the Ranching level (R15): at 9 the 7th–10th do not fit, the whole batch waits.
	var low: Array = Sheet.model(rules, _farm([_coop(six)], {"crop_carrot": 20}, 800, 15, 9))
	_check(low[0].reason == "Ranching Lv10 needed" and low[0].batch == 4, "Ranching 9, six hens: `Ranching Lv10 needed` for the 7th–10th")
	# SEN-C-816: the bag's animals count too, and the price follows; a full coop is no gate while the quota has room.
	var bagged: Array = Sheet.model(rules, _farm([_coop(["hen_white", "hen_brown"])], {"crop_carrot": 15}, 500).merged({"bag_animals": {"coop": ["hen_white"]}}, true))
	_check(bagged[0].count == 3 and bagged[0].reason == "" and bagged[0].tiles[1].need == 360, "two in the coop, one in the bag: 3/14, the 4th–6th's price")
	var inside: Array = Sheet.model(rules, _farm([_coop(["hen_white", "hen_brown"])], {"crop_carrot": 15}, 500).merged({"bag_animals": {"coop": ["hen_white", "hen_brown"]}}, true))
	_check(inside[0].count == 4 and inside[0].batch == 2 and inside[0].tiles[1].need == 240, "an old save at 4 (inside the 4th–6th): the 5th–6th at its share, 240")
	var quota: Array = Sheet.model(rules, _farm([_coop(["hen_white"])], {"crop_carrot": 50}, 5000).merged({"bag_animals": {"coop": six + six + ["hen_white"]}, "other_animals": {}}, true))
	_check(quota[0].count == 14 and quota[0].reason == "Max reached", "one in the coop, 13 in the bag: the quota")
	var elsewhere: Array = Sheet.model(rules, _farm([_coop(["hen_white"])], {"crop_carrot": 50}, 5000).merged({"other_animals": {"coop": 13}}, true))
	_check(elsewhere[0].count == 14 and elsewhere[0].reason == "Max reached", "one here, 13 on the player's other parcels: the quota (other_animals)")
	_check(full[1].reason == "Barn needed" and full[2].reason == "Sheep Pen needed", "only the coop built: the others' grey keys")
	# SEN-C-775 (R15): an empty barn and pen sell their first animal (buy.first: 200, 100 coins, no feed); an animal not open yet
	# says its gate, the farm level before Ranching (the server's order).
	var empty: Array = Sheet.model(rules, _farm([_coop(["hen_white"]), _barn([]), _pen([])], {}, 640))
	_check(empty[1].count == 0 and empty[1].animal == "cow" and empty[1].tiles.map(func(t): return [t.id, t.need]) == [["coins", 200]]
		and empty[1].reason == "" and empty[2].tiles.map(func(t): return [t.id, t.need]) == [["coins", 100]] and empty[2].reason == "",
		"empty barn and pen: 0/8 and 0/16, the first cow 200 coins, the first sheep 100, no feed tile")
	var gated: Array = Sheet.model(rules, _farm([_coop(["hen_white", "hen_brown", "hen_white"]), _barn([]), _pen([])], {"crop_carrot": 5}, 640, 4, 2))
	_check(gated.map(func(e): return e.reason) == ["Ranching Lv3 needed", "Ranching Lv3 needed", "Farm Lv6 needed"],
		"farm Lv4, Ranching 2: the 4th hen and the first cow wait for Ranching 3, the first sheep for farm Lv6 (%s)" % [gated.map(func(e): return e.reason)])

# ---------------------------------------------------------------- the greeting
func _greeting() -> void:
	_clean()
	var town := await _open(_store(_farm([], {}, 0)))
	var names := _key_names(town)
	_check(town.keys.has("animals") and town.keys.animals.label == "Animals" and town.keys.animals.kind == UiCommandButton.Kind.SECONDARY
		and names.back() == "Animals" and names[-2] == "Kitchen", "Scott's greeting: Animals, secondary, last, after Kitchen (%s)" % [names])
	var before := names.slice(0, names.size() - 1)
	# SEN-C-776: the barn's and pen's blueprints are taken free (Take_), and Expand Land follows Upgrade Farm.
	_check(before == ["Take_barn", "Take_sheep_pen", "UpgradeFarm", "ExpandLand", "Kitchen"], "his other keys keep their order (%s)" % [before])
	town.close()
	await process_frame
	# The kitchen's key is left out in rules without its upgrades: Animals is still there (C-599 note §1).
	var kitchen: Dictionary = ParcelFarm.rules().get("kitchen", {})
	var ups = kitchen.get("upgrades")
	kitchen.upgrades = {}
	town = await _open(_store(_farm([], {}, 0)))
	_check(not town.keys.has("kitchen") and _key_names(town).back() == "Animals", "no kitchen upgrades: Animals still last")
	kitchen.upgrades = ups
	town.close()
	await process_frame

func _sheet_rows() -> void:
	_clean()
	var town := await _open_sheet(_store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640)))
	var sheet: Node = town.animals_sheet
	_check(is_instance_valid(sheet) and sheet.title == "Animals" and town.stack.drawer() == sheet, "Animals opens the Animals sheet")
	_check(sheet.cards.keys() == ["coop", "barn", "sheep_pen"], "three cards in order (%s)" % [sheet.cards.keys()])
	var coop: Control = sheet.cards.coop
	_check((coop.find_child("Name", true, false) as Label).text == "Chicken" and (coop.find_child("Count", true, false) as Label).text == "1/14",
		"the chicken's card: Chicken 1/14 (SEN-C-816: over the quota)")
	var tiles: Array = coop.find_child("Needs", true, false).get_children().map(func(t): return [str(t.name), t.item_name, t.have, t.need])
	_check(tiles == [["Need_crop_carrot", "Carrot", 12, 10], ["Need_coins", "Coins", 640, 140]], "its NEED-TILEs, the 2nd–3rd hens' (%s)" % [tiles])
	_check(sheet.keys.coop.label == "Buy" and sheet.keys.coop.reason == "", "Buy")
	var barn: Control = sheet.cards.barn
	_check(sheet.keys.barn.reason == "Barn needed" and sheet.keys.sheep_pen.reason == "Sheep Pen needed"
		and barn.find_child("Count", true, false) == null and barn.find_child("Needs", true, false) == null,
		"a house not built: the grey key says so, no count, no price")
	var icon: TextureRect = barn.find_child("Icon", true, false)
	_check(icon.material is ShaderMaterial and is_equal_approx(icon.modulate.a, Sheet.DIM_ALPHA) and coop.find_child("Icon", true, false).material == null,
		"its picture greyed and faded, the built one's not")
	_check(icon.texture != null and (coop.find_child("Icon", true, false) as TextureRect).texture != null, "each row has its animal's picture")
	sheet.keys.barn.unavailable_pressed.emit(sheet.keys.barn.reason)
	_check(sheet.keys.barn.has_meta(&"_ui_shake") and town.toast.current_text() == "", "a grey key shakes, no toast")
	await create_timer(0.5).timeout   # the greeting's M-05, the panel's M-04 80 later
	# C-704 (SEN-C-701 design v2 §2 / §4, owner SEN-Q-1125): each card a HAND-IN row: `Buy` top right beside the name and
	# count (no longer the card's full-width foot), the feed and coins tiles under them in four equal columns across the
	# card (no longer at the name's right end); a house not built: the name and its gate key on one line.
	var ckey: Control = sheet.keys.coop
	var kr := ckey.get_global_rect()
	var lr := (coop.find_child("Lines", true, false) as Control).get_global_rect()
	var grid := coop.find_child("Needs", true, false) as UiNeedGrid
	var gr := grid.get_global_rect()
	var cr := coop.get_global_rect()
	var ts: Array = grid.tiles()
	var centred: bool = range(ts.size()).all(func(i: int) -> bool:
		return absf(ts[i].position.x + ts[i].size.x * 0.5 - grid.column_width() * (i + 0.5)) < 1.0 and ts[i].size.x <= grid.column_width())
	_check(kr.position.x >= lr.end.x + 7.0 and kr.end.x >= cr.end.x - 13.0 and kr.end.y <= gr.position.y and absf(kr.get_center().y - lr.get_center().y) < 1.5
		and kr.size.x >= 104.0 and kr.size.x < cr.size.x * 0.5, "the hen's Buy top right beside Chicken 1/14, above the tiles (key %s card %s)" % [kr, cr])
	_check(grid.column_count() == 4 and gr.size.x >= cr.size.x - 25.0 and centred and is_equal_approx(ts[0].position.y, ts[1].position.y),
		"its Carrot and Coins tiles in four equal columns across the card, centred (%s)" % [gr])
	# C-707 (SEN-C-701 design v2's row heights): with its tiles the card is 144 high, the Kitchen Upgrades card's height
	# (10 above and under the row, as the kitchen's).
	var hand_in := coop.find_child("HandIn", true, false) as Control
	_check(is_equal_approx(cr.size.y, 144.0) and is_equal_approx(hand_in.position.y, 10.0) and is_equal_approx(cr.size.y - hand_in.get_rect().end.y, 10.0),
		"the hen's card is 144 high, 10 above and under its row (card %s row %s)" % [cr, hand_in.get_rect()])
	# C-711 (SEN-C-701 design v2's white rows, radius 16): every card's corners 16, the Kitchen Upgrades card's.
	var radii: Array = sheet.cards.values().map(func(c: Control): return (c.get_theme_stylebox(&"panel") as UiStyleBox).corner_radius)
	_check(radii == [Vector4.ONE * 16.0, Vector4.ONE * 16.0, Vector4.ONE * 16.0], "every card's corners 16, the kitchen card's (%s)" % [radii])
	var pen_key := (sheet.keys.sheep_pen as Control).get_global_rect()
	var pen_name := (sheet.cards.sheep_pen.find_child("Name", true, false) as Control).get_global_rect()
	_check(absf(pen_key.get_center().y - pen_name.get_center().y) < 1.5 and pen_key.position.x > pen_name.end.x,
		"no sheep pen: `Sheep Pen needed` beside the name, on its line")
	# SEN-C-684 (design SEN-C-682 D-1848, owner SEN-Q-1079): a 336-wide modal panel, `Animals` on its tag, `hero_parcel` for a
	# hero, ✕ for the foot's Close; the cards inside it.
	var frame: Rect2 = sheet.frame.get_global_rect()
	_check(sheet is UiModalPanel and is_equal_approx(frame.size.x, 336.0) and sheet.tag().text == "Animals" and sheet.hero == UiArt.hero("parcel")
		and sheet.find_children("*", "UiDismissButton", true, false).is_empty() and sheet.close_button().is_visible_in_tree(),
		"a 336-wide modal panel: Animals on the tag, hero_parcel, ✕, no Close at the foot (%s)" % frame)
	var inner: Rect2 = frame.grow_individual(-sheet.SIDE, 0, -sheet.SIDE, 0)
	var inside: Array = sheet.cards.values().map(func(c: Control): return c.get_global_rect().position.x >= inner.position.x - 0.5 \
		and c.get_global_rect().end.x <= inner.end.x + 0.5)
	_check(inside == [true, true, true] and frame.end.x <= root.get_visible_rect().size.x + 0.5 and frame.end.y <= root.get_visible_rect().size.y + 0.5,
		"the cards stay inside the panel, the panel on the screen")
	town.close()
	await process_frame

# ---------------------------------------------------------------- buying
func _buy() -> void:
	_clean()
	var store := _store(_farm([_coop(["hen_white"]), _pen(["sheep"])], {"crop_carrot": 12, "wild_herb": 6}, 640))
	var slow := SlowStore.new(store)
	var town := await _open_sheet(slow)
	var sheet: Node = town.animals_sheet
	slow.hold = true
	sheet.keys.coop.activated.emit()
	await process_frame
	_check(sheet.holding == 1 and sheet.keys.coop.find_child("Dots", true, false) != null and sheet.keys.coop.label == ""
		and sheet.keys.values().all(func(k: UiCommandButton): return k.is_busy()), "out: the pressed key shows dots, every key is still")
	sheet.keys.sheep_pen.pressed.emit()
	_check(slow.sent == 1, "another row's Buy does nothing while one is out (SEN-C-599#45 ①)")
	_check(store.read().farm.coins == 640 and (Sheet.model(ParcelFarm.rules(), town.farm)[0].count == 1), "nothing shown before the answer")
	slow.hold = false
	for i in 4: await process_frame
	sheet = town.animals_sheet
	var saved: Dictionary = store.read().farm
	_check(saved.coins == 500 and saved.bag.crop_carrot == 2 and saved.buildings[0].animals == ["hen_white"]
		and saved.get("bag_animals", {}) == {"coop": ["hen_brown", "hen_white"]},
		"bought the 2nd–3rd hens (SEN-C-825): 140 coins and 10 carrots taken, both in the bag (SEN-C-816)")
	_check((sheet.cards.coop.find_child("Count", true, false) as Label).text == "3/14" and sheet.keys.coop.label == "Buy"
		and not sheet.keys.values().any(func(k: UiCommandButton): return k.is_busy()), "the sheet redrawn: 3/14, Buy again")
	var tiles: Array = sheet.cards.coop.find_child("Needs", true, false).get_children().map(func(t): return [t.have, t.need])
	_check(tiles == [[2, 15], [500, 360]], "the next batch's price (4th–6th) and the balances follow the save (%s)" % [tiles])
	_check(sheet.cards.sheep_pen.find_child("Needs", true, false).get_children()[1].have == 500, "every row's coins follow it")
	_check(town.toast.current_text() == "2 Chickens added to Bag", "the purchase is announced: 2 Chickens added to Bag (%s)" % town.toast.current_text())
	_toast_under(town, sheet)
	town.close()
	await process_frame

## SEN-C-684 (SEN-C-682 §1, Q and R frames): no decision area, so the toast's top is 8 under the panel's foot. SEN-C-688:
## where it does not fit whole there (SPACE_S4 over the screen's bottom), its bottom 8 above the header band if the screen
## has the room over it, else over the band, centred on it — never on ✕'s hit area, the body or any key. Returns where it
## went: `under`, `above` or `over`.
func _toast_under(town: Node, sheet: Node) -> String:
	var t: Rect2 = town.toast._panel.get_global_rect()
	var screen := root.get_visible_rect().size
	var band: Rect2 = sheet.band()
	var body: float = sheet.body.get_global_rect().position.y
	var place := "under"
	if sheet.foot() + sheet.TOAST_GAP + t.size.y > screen.y - UiTokens.SPACE_S4:
		place = "above" if band.position.y - UiTokens.SPACE_S4 - t.size.y >= sheet.safe_top() else "over"
	var at := {
		"under": absf(t.position.y - (sheet.foot() + sheet.TOAST_GAP)) <= 0.5,
		"above": absf(t.end.y - (band.position.y - UiTokens.SPACE_S4)) <= 0.5,
		"over": t.get_center().distance_to(band.get_center()) <= 0.5 and t.end.y <= body + 0.5,
	}
	_check(at[place] and is_equal_approx(t.size.x, ToastLayer.NARROW_WIDTH) and not t.intersects(sheet.close_rect())
		and t.position.y >= 0.0 and t.end.y <= screen.y and sheet.keys.values().all(func(k: Control): return not k.get_global_rect().intersects(t)),
		"the toast %s the panel, off ✕ and its keys (%s; foot %.0f, band %s, body from %.0f)" % [place, t, sheet.foot(), band, body])
	return place

## SEN-C-688: the toast stays with the panel as the screen gets shorter. Opened on 360 × 800 with three rows, the toast 8
## under the foot; the screen cut to 640 (the project's least logical height: a window cut further only widens the view),
## the top kept and the foot at the screen's foot, the toast 8 above the band — each off ✕ and every key. (Over the band:
## test_parcel_town's counter, whose three bag rows reach the 640 screen's top.)
func _short_screen_toasts() -> void:
	_clean()
	var was := root.size
	root.size = Vector2i(360, 800)
	var store := _store(_farm([_coop(["hen_white"]), _barn(["cow"]), _pen(["sheep"])], {"crop_carrot": 12, "crop_corn": 10, "wild_herb": 6}, 900))
	var town := await _open_sheet(store)
	var sheet: Node = town.animals_sheet
	await create_timer(0.5).timeout   # M-04, its top kept
	sheet.keys.coop.activated.emit()
	for i in 3: await process_frame
	_check(town.toast.current_text() == "2 Chickens added to Bag", "bought: 2 Chickens added to Bag")
	var places := []
	for h in [800, 640]:
		root.size = Vector2i(360, h)
		for i in 4: await process_frame
		places.append(_toast_under(town, sheet))
	# SEN-C-777: the auto feeder's card makes the panel taller: on 640 it leaves no room above the band, so over it (SEN-C-688's last case).
	_check(places == ["under", "over"], "800 high: under the foot; cut to 640: over the band (%s)" % [places])
	town.close()
	await process_frame
	root.size = was

func _refusals() -> void:
	# The save changed under the sheet (coins spent elsewhere): no toast, the row's grey key says why.
	_clean()
	var store := _store(_farm([_barn(["cow"])], {"crop_corn": 30}, 950))
	var town := await _open_sheet(store)
	var sheet: Node = town.animals_sheet
	_check(sheet.keys.barn.reason == "", "the cow can be bought")
	var spent: Dictionary = store.read().farm
	spent.coins = 850
	store._save(ParcelFarm.normalize(spent), int(store.read().farm_version))
	town.farm_version = int(store.read().farm_version)
	var r: Dictionary = await town.buy_animal(2)
	for i in 3: await process_frame
	sheet = town.animals_sheet
	_check(not r.ok and r.code == "NOT_ENOUGH_COINS" and town.toast.current_text() != "Couldn't buy. Try again.",
		"refused for the coins: no `Couldn't buy` toast (SEN-C-599#45 ②)")
	_check(sheet.keys.barn.reason == "Buy" and sheet.keys.barn.is_unavailable() and store.read().farm.buildings[0].animals == ["cow"]
		and store.read().farm.coins == 850 and sheet.cards.barn.find_child("Need_coins", true, false).state() == UiNeedTile.State.SHORT,
		"the key is a grey `Buy` and the Coins tile amber (C-704), nothing taken")
	town.close()
	await process_frame
	# The send fails (no connection): `Couldn't buy. Try again.`, nothing taken, the keys back.
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	var down := DownStore.new(store)
	town = await _open_sheet(down)
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	sheet = town.animals_sheet
	_check(not r.ok and town.toast.current_text() == "Couldn't buy. Try again.", "a failed send: `Couldn't buy. Try again.`")
	_toast_under(town, sheet)
	_check(store.read().farm.coins == 640 and store.read().farm.buildings[0].animals == ["hen_white"] and sheet.holding == 0
		and sheet.keys.coop.label == "Buy" and not sheet.keys.coop.is_busy(), "nothing taken, Buy back")
	town.close()
	await process_frame
	# A version conflict (the farm moved on elsewhere) is not the save refusing it: the sheet reads the new save and says try again.
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	town = await _open_sheet(store)
	town.farm_version = 1
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	_check(not r.ok and r.code == "VERSION_CONFLICT" and town.toast.current_text() == "Couldn't buy. Try again."
		and store.read().farm.coins == 640, "a version conflict: try again, nothing taken")
	town.close()
	await process_frame
	# A version conflict because the coins went elsewhere (V-2274): the answer carries the new save, which refuses
	# the row, so only its grey key — no `Couldn't buy. Try again.`.
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	town = await _open_sheet(store)
	sheet = town.animals_sheet
	_check(sheet.keys.coop.reason == "", "the hen can be bought")
	var stale := int(store.read().farm_version)
	var poorer: Dictionary = store.read().farm
	poorer.coins = 50
	store._save(ParcelFarm.normalize(poorer), stale + 1)
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	sheet = town.animals_sheet
	_check(not r.ok and r.code == "VERSION_CONFLICT" and town.toast.current_text() != "Couldn't buy. Try again.",
		"a version conflict whose save refuses the row: no `Couldn't buy` toast (SEN-C-599#45 ②, V-2274)")
	_check(sheet.keys.coop.reason == "Buy" and sheet.keys.coop.is_unavailable() and store.read().farm.coins == 50
		and store.read().farm.buildings[0].animals == ["hen_white"] and not sheet.keys.coop.is_busy(),
		"the key is a grey `Buy`, nothing taken")
	town.close()
	await process_frame

# ---------------------------------------------------------------- 简体中文 (SEN-C-655)
## The words follow the UI's own auto-translation (C-655#39; LOCK-23's English default, C-144). Translating in 简体中文:
## the key, the sheet and its toasts read PM's final copy (C-655#7, C-45) word for word, and the same short words
## (`Buy`, `Coins`, `Cow` …) stay English on every other screen. Under a root that does not translate (the dynamic
## farm's, dynamic_farm_map.tscn) everything stays English in 简体中文 too, like the page's Close and Scott's other keys.
func _chinese() -> void:
	var device := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	_check(TranslationServer.translate("Close") == "关闭", "the Journey table is in (Close → %s)" % TranslationServer.translate("Close"))
	var leaks: Array = ["Animals", "Buy", "Coins", "Chicken", "Cow", "Sheep", "Corn", "Wild Herb", "Coop", "Barn", "Sheep Pen",
		"Need %d more coins", "Need %d more %s"].filter(func(w: String) -> bool: return TranslationServer.translate(w) != w)
	_check(leaks.is_empty(), "the sheet's words stay English on other screens (translated: %s)" % [leaks])
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/localization/zh_CN.json"))
	_check(not raw.has("Need %d more %s@animals"), "no shared `Need %d more %s` line (not in C-655#7; C-655#39)")
	var rules := ParcelFarm.rules()
	var english: Array = Sheet.model(rules, _farm([], {}, 640))
	_check(english.map(func(e): return e.name) == ["Chicken", "Cow", "Sheep"] and english[0].reason == "Coop needed",
		"not translating (the default): English in 简体中文 too")
	var bare: Array = Sheet.model(rules, _farm([], {}, 640), true)
	_check(bare.map(func(e): return e.name) == ["鸡", "奶牛", "羊"] and bare.map(func(e): return e.en) == ["Chicken", "Cow", "Sheep"],
		"rows: 鸡, 奶牛, 羊 (%s)" % [bare.map(func(e): return e.name)])
	_check(bare.map(func(e): return e.reason) == ["需要鸡舍", "需要牛棚", "需要羊圈"], "no house: 需要鸡舍 / 需要牛棚 / 需要羊圈 (%s)" % [bare.map(func(e): return e.reason)])
	var rows: Array = Sheet.model(rules, _farm([_coop(["hen_white"]), _barn(["cow"]), _pen(["sheep"])],
		{"crop_carrot": 12, "crop_corn": 9, "wild_herb": 42}, 2500), true)
	var tile_names: Array = rows.map(func(e): return e.tiles.map(func(t): return t.name))
	_check(tile_names == [["胡萝卜", "金币"], ["玉米", "金币"], ["野香草", "金币"]], "tiles: 胡萝卜 / 玉米 / 野香草, 金币 (%s)" % [tile_names])
	_check(rows.map(func(e): return e.reason) == ["", "购买", ""], "corn short: a grey 购买 (C-704) (%s)" % [rows.map(func(e): return e.reason)])
	var short: Array = Sheet.model(rules, _farm([_coop(["hen_white", "hen_brown"]), _barn(["cow"]), _pen(["sheep"])],
		{"crop_carrot": 2, "crop_corn": 10, "wild_herb": 3}, 180), true)
	_check(short.map(func(e): return e.reason) == ["购买", "购买", "购买"], "short: a grey 购买 each (%s)" % [short.map(func(e): return e.reason)])
	var six := ["hen_white", "hen_brown", "hen_white", "hen_brown", "hen_white", "hen_brown"]
	var cows := ["cow", "cow", "cow", "cow"]
	var sheep := ["sheep", "sheep", "sheep", "sheep", "sheep", "sheep", "sheep", "sheep"]
	# SEN-C-816: at the quota, the houses' and the bag's.
	var full: Array = Sheet.model(rules, _farm([_coop(six), _barn(cows), _pen(sheep)], {}, 0).merged({"bag_animals":
		{"coop": six + ["hen_white", "hen_brown"], "barn": cows, "sheep_pen": sheep}}, true), true)
	_check(full.map(func(e): return e.reason) == ["已达上限", "已达上限", "已达上限"], "full: %s" % [full.map(func(e): return e.reason)])
	# C-707: the gap lines went with C-704's grey `Buy` (the amber tile shows the gap): no `Need N more Carrot` here.
	_check(Sheet.get_script_method_list().all(func(m: Dictionary) -> bool: return m.name != "short_of") and not Sheet.COPY.has("short") and not Sheet.COPY.has("coins")
		and raw.keys().filter(func(k: String) -> bool: return k.begins_with("Need ") and k.ends_with("@animals")).is_empty(),
		"no gap lines: short_of, its copy and the table's `Need %d more …@animals` are gone")
	_check(["Chicken", "Cow", "Sheep"].map(func(n): return Sheet.added(n, true)) == ["买到一只鸡，已放进背包", "买到一头奶牛，已放进背包", "买到一只羊，已放进背包"], "bought toasts")
	# SEN-C-825: a batch's toast counts it (the table's line keeps the count's `%d`).
	_check(["Chicken", "Cow", "Sheep"].map(func(n): return Sheet.added(n, true, 3)) == ["买到 3 只鸡，已放进背包", "买到 3 头奶牛，已放进背包", "买到 3 只羊，已放进背包"]
		and ["Chicken", "Cow", "Sheep"].map(func(n): return Sheet.added(n, false, 4)) == ["4 Chickens added to Bag", "4 Cows added to Bag", "4 Sheep added to Bag"],
		"batch toasts (PM, C-825#13): 买到 3 只鸡… / 4 Chickens added to Bag …")
	# A UI that translates: the greeting, the sheet and a purchase in PM's Chinese.
	_clean()
	var store := _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	var town := await _open(store)
	_check(town.can_auto_translate() and town.keys.animals.label == "动物", "translating: Scott's key 动物 (%s)" % town.keys.animals.label)
	town.keys.animals.activated.emit()
	for i in 4: await process_frame
	var sheet: Node = town.animals_sheet
	_check(sheet.translating and sheet.title == "动物" and sheet.tag().text == "动物" and sheet.keys.coop.label == "购买" and sheet.keys.barn.reason == "需要牛棚",
		"the sheet: 动物, 购买, 需要牛棚")
	_check((sheet.cards.coop.find_child("Name", true, false) as Label).text == "鸡", "the card: 鸡")
	var tiles: Array = sheet.cards.coop.find_child("Needs", true, false).get_children().map(func(t): return t.item_name)
	_check(tiles == ["胡萝卜", "金币"], "its NEED-TILEs: 胡萝卜, 金币 (%s)" % [tiles])
	var r: Dictionary = await town.buy_animal(1)
	for i in 3: await process_frame
	_check(r.ok and town.toast.current_text() == "买到 2 只鸡，已放进背包", "bought: 买到 2 只鸡，已放进背包 (%s)" % town.toast.current_text())
	town.close()
	await process_frame
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	town = await _open_sheet(DownStore.new(store))
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	_check(not r.ok and town.toast.current_text() == "购买失败，请重试。", "a failed send: 购买失败，请重试。 (%s)" % town.toast.current_text())
	town.close()
	await process_frame
	# Under the dynamic farm's root (auto-translation off): English in 简体中文, as the rest of the page.
	var holder := Control.new()
	holder.name = "NoTranslate"
	holder.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(holder)
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	town = Town.open(holder, Town.CARPENTER, store, PARCEL, DIR.path_join("met.json"))
	for i in 4: await process_frame
	_check(not town.can_auto_translate() and town.keys.animals.label == "Animals", "not translating: Scott's key Animals (%s)" % town.keys.animals.label)
	town.keys.animals.activated.emit()
	for i in 4: await process_frame
	sheet = town.animals_sheet
	var names: Array = sheet.cards.values().map(func(c: Control): return (c.find_child("Name", true, false) as Label).text)
	tiles = sheet.cards.coop.find_child("Needs", true, false).get_children().map(func(t): return t.item_name)
	_check(not sheet.translating and sheet.title == "Animals" and names == ["Chicken", "Cow", "Sheep"] and sheet.keys.coop.label == "Buy"
		and sheet.keys.barn.reason == "Barn needed" and tiles == ["Carrot", "Coins"],
		"the sheet in English: Animals, Chicken/Cow/Sheep, Buy, Barn needed, Carrot/Coins (%s, %s)" % [names, tiles])
	_check(not sheet.tag().can_auto_translate() and sheet.tag().text == "Animals", "its name tag is not translated either (English like the page)")
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	_check(r.ok and town.toast.current_text() == "2 Chickens added to Bag", "bought: 2 Chickens added to Bag (%s)" % town.toast.current_text())
	town.close()
	await process_frame
	_clean()
	store = _store(_farm([_coop(["hen_white"])], {"crop_carrot": 12}, 640))
	town = Town.open(holder, Town.CARPENTER, DownStore.new(store), PARCEL, DIR.path_join("met.json"))
	for i in 4: await process_frame
	town.keys.animals.activated.emit()
	for i in 4: await process_frame
	r = await town.buy_animal(1)
	for i in 3: await process_frame
	_check(not r.ok and town.toast.current_text() == "Couldn't buy. Try again.", "a failed send: Couldn't buy. Try again. (%s)" % town.toast.current_text())
	town.close()
	await process_frame
	holder.queue_free()
	TranslationServer.set_locale("en")
	var back: Array = Sheet.model(rules, _farm([], {}, 640), true)
	_check(back.map(func(e): return e.name) == ["Chicken", "Cow", "Sheep"] and back[0].reason == "Coop needed", "English locale: Chicken, Coop needed")
	TranslationServer.set_locale(device)

# ---------------------------------------------------------------- the farm
func _farm_draws_it() -> void:
	var rules := ParcelFarm.rules()
	var walk := Walk.new(Data.decode(Fixture.farm()))
	var host := LivestockScene.new()
	host.setup(walk)
	root.add_child(host)
	var farm := ParcelFarm.empty_state()
	farm.buildings = [{"id": 1, "type": "coop", "model": "chicken_yard", "x": 2, "y": 2, "width": 7, "depth": 5, "rotation": 0,
		"built_at": T0, "animals": ["hen_white"]}]
	host.sync(farm, rules, T0)
	var first: Node = host._yards[1].root
	_check(host.snapshot()[1].animals.size() == 1, "farm: one hen in the coop")
	# SEN-C-816: a bought hen waits in the bag; placed, she is drawn in the coop at once.
	var bought := ParcelFarm.apply(rules, farm.merged({"bag": {"crop_carrot": 10}, "coins": 140}, true), [{"type": "buy_animal", "building": 1}], T0)
	host.sync(bought.state, rules, T0)
	_check(host.snapshot()[1].animals.size() == 1, "farm: the bought hens are in the bag, not the coop")
	bought = ParcelFarm.apply(rules, bought.state, [{"type": "place_animal", "building": 1}], T0)
	host.sync(bought.state, rules, T0)
	_check(host.snapshot()[1].animals.size() == 2 and host._yards[1].root != first, "farm: the placed hen is drawn in the coop at once")
	host.sync(bought.state, rules, T0)
	_check(host.snapshot()[1].animals.size() == 2, "farm: the same herd is not drawn again")
	host.free()

## Holds `send` while `hold` is up (the purchase in flight), counting the sends.
class SlowStore extends RefCounted:
	var inner: RefCounted
	var hold := false
	var sent := 0
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(base_version: int, commands: Array) -> Dictionary:
		sent += 1
		var tree := Engine.get_main_loop() as SceneTree
		while hold: await tree.process_frame
		return inner.send(base_version, commands)

## Reads, but every send fails (no connection).
class DownStore extends RefCounted:
	var inner: RefCounted
	func _init(p_inner: RefCounted) -> void: inner = p_inner
	func read() -> Dictionary: return inner.read()
	func send(_base_version: int, _commands: Array) -> Dictionary: return {"ok": false, "code": "NETWORK", "index": 0}
