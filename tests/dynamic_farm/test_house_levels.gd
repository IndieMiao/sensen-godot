extends SceneTree
## SEN-C-795 (R17 per building, owner SEN-Q-1231 / SEN-Q-1254 A; SEN-C-771 v2 rules 1–3, 6, 8): the client copy of a livestock
## building's own level against the server on the shared cases (fixtures/house_level_cases.json, also run by
## server/test/parcels/house_levels.test.ts), the shipped levels in the rules, malformed ones refused as the server refuses them,
## a level read back from the save, and the demolish refund of an upgraded building.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_house_levels.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var scene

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
	_saves()
	_refund()
	_models()
	raw = Fixture.farm()
	dir = "user://test_house_levels_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	await _flow()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("HOUSE_LEVEL_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The R17 table per building (SEN-C-771 v2 §3.2): Lv2 / Lv3 farm levels, prices, capacity and bonus; Lv1 the Q-957 numbers.
func _rules() -> void:
	var rules := ParcelFarm.rules()
	var want := {
		"coop": {"cap": [6, 10, 14], "levels": [[9, 2400, 30, 20, 15], [13, 9000, 60, 40, 30]]},
		"barn": {"cap": [4, 6, 8], "levels": [[11, 5000, 50, 40, 15], [15, 12000, 80, 60, 30]]},
		"sheep_pen": {"cap": [8, 12, 16], "levels": [[13, 6000, 50, 50, 15], [15, 14000, 80, 80, 30]]},
	}
	for type: String in want:
		var l: Dictionary = rules.buildings[type].livestock
		_check([1, 2, 3].map(func(n): return ParcelFarm.house_capacity(l, n)) == want[type].cap, "%s: holds %s by level" % [type, want[type].cap])
		_check([1, 2, 3].map(func(n): return ParcelFarm.house_bonus(l, n)) == [0, 15, 30], "%s: 15 %% more at Lv2, 30 %% at Lv3" % type)
		var got: Array = (l.levels as Array).map(func(v): return [v.farm_level, v.coins, v.materials.wood, v.materials.stone, v.bonus_percent])
		_check(got == want[type].levels, "%s: the R17 table %s" % [type, got])
		_check(ParcelFarm.next_house_level(l, 3).is_empty(), "%s: Lv3 is the top" % type)
	var coop: Dictionary = rules.buildings.coop.livestock
	_check(ParcelFarm.house_level(coop, {}) == 1 and ParcelFarm.house_level(coop, {"level": 0}) == 1 and ParcelFarm.house_level(coop, {"level": "2"}) == 1
		and ParcelFarm.house_level(coop, {"level": 2}) == 2 and ParcelFarm.house_level(coop, {"level": 9}) == 3, "level: none or malformed is 1, past the top the top")
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ParcelFarm.RULES_PATH))
	var bad := func(change: Callable) -> bool:
		var copy: Dictionary = raw.duplicate(true)
		change.call(copy.buildings.coop.livestock)
		return ParcelFarm.parse_rules(copy).is_empty()
	_check(not bad.call(func(_l): pass), "rules: the shipped levels parse")
	_check(not bad.call(func(l): l.erase("levels")), "rules: no levels parses (no upgrades)")
	_check(bad.call(func(l): l.capacity = 0), "rules: capacity 0 refused")
	_check(bad.call(func(l): l.capacity = 15), "rules: capacity past buy.max refused")
	_check(bad.call(func(l): l.levels = []), "rules: empty levels refused")
	_check(bad.call(func(l): l.levels[0].capacity = 5), "rules: a level holding fewer than the one under it refused")
	_check(bad.call(func(l): l.levels[1].capacity = 15), "rules: a level past buy.max refused")
	_check(bad.call(func(l): l.levels[1].farm_level = 8), "rules: a level opening before the one under it refused")
	_check(bad.call(func(l): l.levels[0].materials = {"wood": 0}), "rules: a material of 0 refused")
	_check(bad.call(func(l): l.levels[0].bonus_percent = 1001), "rules: a bonus past 1000 refused")
	_check(bad.call(func(l): l.levels[0].erase("coins")), "rules: a level without its coins refused")

func _cases() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/house_level_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 10, "house level cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "buildings": r.state.buildings, "drops": r.state.drops, "coins": r.state.coins, "bag": r.state.bag} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		if r.ok and r.state.has("bag_animals"): got.bag_animals = r.state.bag_animals
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "house level case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "house level case '%s': the input save is untouched" % c.name)

## A building's level survives the save's JSON; an old save's building reads at Lv1 (no field).
func _saves() -> void:
	var rules := ParcelFarm.rules()
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/house_level_cases.json"))
	var c: Dictionary = shared.cases[0]
	var up: Dictionary = ParcelFarm.apply(rules, ParcelFarm.normalize(c.farm), c.commands, int(c.now)).state
	var reread := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(up)))
	_check(int(reread.buildings[1].level) == 2 and not reread.buildings[0].has("level"), "saves: the upgraded coop reads back at Lv2, the other without a level")
	var odd: Dictionary = c.farm.duplicate(true)
	odd.buildings[0].level = "3"
	_check(not ParcelFarm.normalize(odd).buildings[0].has("level"), "saves: a malformed level is dropped (Lv1)")

## Demolishing an upgraded building gives a fifth of its upgrades too (SEN-Q-1254 A ②; a Lv3 coop 2,280 coins, 18 Timber, 12 Stone).
func _refund() -> void:
	var rules := ParcelFarm.rules()
	var plain := ParcelFarm.demolish_refund(rules, "coop", 1)
	var three := ParcelFarm.demolish_refund(rules, "coop", 1, 3)
	_check(int(three.coins) - int(plain.coins) == 2280 and int(three.materials.wood) - int(plain.materials.get("wood", 0)) == 18
		and int(three.materials.stone) - int(plain.materials.get("stone", 0)) == 12, "refund: a Lv3 coop's upgrades give back 2,280, 18, 12: %s" % three)
	var barn := ParcelFarm.demolish_refund(rules, "barn", 2, 2)
	var barn1 := ParcelFarm.demolish_refund(rules, "barn", 2)
	_check(int(barn.coins) - int(barn1.coins) == 1000 and int(barn.materials.wood) - int(barn1.materials.wood) == 10, "refund: a Lv2 barn 1,000 coins, 10 Timber more")
	var farm := {"buildings": [{"id": 4, "type": "coop", "model": "chicken_yard", "x": 2, "y": 2, "width": 7, "depth": 5, "rotation": 0, "built_at": 0,
		"animals": ["hen_white"], "level": 3}], "drops": []}
	_check(ParcelFarm.demolish_returns(rules, farm, 4, 0) == {"coins": 2280, "wood": 20, "stone": 13}, "refund: the Demolish question's returns count the upgrades: %s" % ParcelFarm.demolish_returns(rules, farm, 4, 0))

## The page's upgrade cards, the pick list and the Animals sheet's building, from a save (no scene).
func _models() -> void:
	# Loaded here, not preloaded: their scripts name the project's autoloads, which a --script run has only once started.
	var Book = load("res://scenes/dynamic_farm/blueprint_book.gd")
	var Arrange = load("res://scenes/dynamic_farm/building_arrange.gd")
	var Sheet = load("res://scenes/dynamic_farm/animals_sheet.gd")
	var rules := ParcelFarm.rules()
	var name_of := func(id: String) -> String: return id.capitalize()
	var icon_of := func(_id: String) -> Texture2D: return null
	var coop := func(id: int, level: int, hens: int) -> Dictionary:
		var b := {"id": id, "type": "coop", "model": "chicken_yard", "x": 2 + id * 10, "y": 2, "width": 7, "depth": 5, "rotation": 0, "built_at": 0,
			"animals": range(hens).map(func(_i): return "hen_white")}
		if level > 1: b.level = level
		return b
	var farm := {"level": 8, "coins": 3000, "bag": {"wood": 30, "stone": 10}, "buildings": [coop.call(1, 1, 6), coop.call(2, 1, 3)], "drops": []}
	_check(Book.upgrade_entries_for(rules, farm, name_of, icon_of).is_empty(), "page: below farm Lv9 no coop upgrade card")
	farm.level = 13
	var cards: Array = Book.upgrade_entries_for(rules, farm, name_of, icon_of)
	_check(cards.map(func(e): return e.id) == ["coop@2"], "page: two Lv1 coops, farm Lv13: one card, Coop Lv2 (no Lv2 coop for a Lv3 card): %s" % [cards.map(func(e): return e.id)])
	_check(cards[0].name == "Coop Lv2" and cards[0].effect == "Holds 10 · Egg +15%" and cards[0].count == 2, "page: `Coop Lv2`, `Holds 10 · Egg +15%%`, 2 at Lv1: %s" % cards[0])
	_check(cards[0].materials.map(func(m): return [m.item, m.have, m.need]) == [["coins", 3000, 2400], ["wood", 30, 30], ["stone", 10, 20]]
		and cards[0].reason == "Upgrade", "page: its price Coins 3000/2400, Timber 30/30, Stone 10/20; short of Stone a grey Upgrade")
	farm.buildings[1].level = 2
	farm.bag = {"wood": 99, "stone": 99}
	farm.coins = 99999
	cards = Book.upgrade_entries_for(rules, farm, name_of, icon_of)
	_check(cards.map(func(e): return [e.id, e.count, e.reason]) == [["coop@2", 1, ""], ["coop@3", 1, ""]], "page: a Lv1 and a Lv2 coop: both cards, each 1: %s" % [cards])
	_check(Arrange.pickable(rules, farm, "coop", 2) == [1] and Arrange.pickable(rules, farm, "coop", 3) == [2], "pick: Lv2 picks the Lv1 coop, Lv3 the Lv2 one")
	# SEN-C-816: the Animals sheet counts every hen (both coops) over the player's quota, buy.max (9/14), not one coop's room.
	var row: Dictionary = Sheet.model(rules, farm)[0]
	_check(row.building == 1 and row.count == 9 and row.max == 14 and row.reason != "Max reached", "animals: 9/14 whatever the coops hold: %s" % row)
	farm.buildings[1].animals = range(8).map(func(_i): return "hen_white")
	row = Sheet.model(rules, farm)[0]
	_check(row.count == 14 and row.max == 14 and row.reason == "Max reached", "animals: 14 hens: `Max reached`: %s" % row)

## The Blueprints page's Coop Lv2 card, the pick mode with only the Lv1 coops marked, the card and Upgrade in the scene.
func _flow() -> void:
	var store := LocalStore.new(raw.block_id, dir)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.level = 2
	seeded.welcomed_at = now - 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"wood": 30, "stone": 30}
	seeded.land_steps = 4   # SEN-C-793: room for two coops side by side in the parcel's land
	store._save(seeded, 2)
	var farming := await _open(store)
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 3)
	await _close()
	farming = await _open(store)
	for i in 2:
		var why: Array = scene.book_entries().filter(func(e): return e.type == "coop").map(func(e): return e.reason)
		_check(await _place("coop"), "coop %d is placed (%s)" % [i + 1, why])
	await _close()
	var saved: Dictionary = store._load()
	saved.farm.level = 13
	saved.farm.coins = 3000
	saved.farm.bag = {"wood": 40, "stone": 30}
	store._save(saved.farm, int(saved.version) + 1)
	farming = await _open(store)
	scene.open_book()
	await process_frame
	var book = scene._book
	_check(book != null and book.upgrade_keys.has("coop@2") and not book.upgrade_keys.has("coop@3"), "the book shows Coop Lv2 only")
	var card: Control = book.upgrade_card("coop@2") if book != null else null
	_check(card != null and card.find_child("Name", true, false).text == "Coop Lv2" and card.find_child("Effect", true, false).text == "Holds 10 · Egg +15%",
		"the card: Coop Lv2, Holds 10 · Egg +15 %")
	book.upgrade_keys["coop@2"].pressed.emit()
	await process_frame
	await process_frame
	var arrange = scene._arrange
	_check(arrange != null and arrange.pick_level == 2 and arrange.markers.size() == 2 and not farming.bag_open(),
		"Upgrade: the bag goes, the two Lv1 coops are marked")
	var ids: Array = arrange.markers.keys()
	arrange.select(int(ids[0]))
	await process_frame
	_check(arrange.card != null and arrange.card.find_child("Name", true, false).text == "Coop · Lv 1" and arrange.upgrade_key != null
		and arrange.upgrade_key.reason == "" and arrange.move_key == null, "a coop's card: `Coop · Lv 1`, Upgrade (no Move)")
	_check(arrange.upgrade_tiles.size() == 3, "its price: Coins, Timber, Stone")
	await process_frame
	var folded: Array = arrange.upgrade_tiles.map(func(t): return t.stacked())
	_check(folded.all(func(f): return f == folded[0]), "the price tiles fold alike (C-795#34): %s" % [folded])
	arrange.upgrade_key.pressed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while scene._arrange != null and Time.get_ticks_msec() < deadline: await process_frame
	var levels: Array = scene.buildings_state().map(func(b): return int(b.get("level", 1)))
	_check(scene._arrange == null and levels.count(2) == 1 and levels.count(1) == 1, "upgraded: one coop Lv2, the other Lv1, the mode ends: %s" % [levels])
	_check(int(farming.farm.coins) == 600 and farming.farm.bag == {"wood": 10, "stone": 10}, "2,400 coins, 30 Timber, 20 Stone taken: %s %s" % [farming.farm.coins, farming.farm.bag])
	# The page now has the Lv3 card (the Lv2 coop) and still Lv2 (the other one), both short of coins.
	scene.open_book()
	await process_frame
	book = scene._book
	_check(book.upgrade_keys.has("coop@2") and book.upgrade_keys.has("coop@3") and book.upgrade_keys["coop@3"].reason == "Upgrade",
		"Coop Lv2 and Lv3 cards; short: a grey Upgrade")
	scene.close_book()
	await _close()

func _open(store: RefCounted) -> Node:
	var args := {"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store}
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 10000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return farming

func _close() -> void:
	scene.queue_free()
	await process_frame
	await process_frame

## Places `type` from the book where its preview starts (turning it until it fits).
func _place(type: String) -> bool:
	if not scene.book_open(): scene.open_book()
	await process_frame
	if scene._book == null or not scene._book.keys.has(type): return false
	scene._book.keys[type].pressed.emit()
	await process_frame
	var p = scene._placement
	if p == null: return false
	for i in 4:
		if p.reason == "": break
		p.turn()
	if p.reason != "": return false
	p._bar.confirmed.emit()
	var deadline := Time.get_ticks_msec() + 5000
	while (scene._placement != null or scene._sending) and Time.get_ticks_msec() < deadline: await process_frame
	for _i in 3: await process_frame
	return true

func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	if v is Array: return v.map(_ints)
	return v
