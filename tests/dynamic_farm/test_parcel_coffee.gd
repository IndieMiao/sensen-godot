extends SceneTree
## SEN-C-629: Jasmine's Coffee on the client. The states her greeting's Coffee key, the bag's Drink key and the Energy
## card's Coffee tile read (ParcelCoffee, on the server's rules mirrored from SEN-C-628), her greeting on the local
## stand-in for the parcel save (take, the cooldown counted down, a cup held, a refusal for a save moved on, a failure),
## and the map opening on Washington Square's card when the farm asks for it (the tile's Show on map, LOCK-08).
## Copy: PM's final on SEN-C-627#42. The farm scene's own path (the card, the bag's Drink, the door without Rest) is in
## test_parcel_farming_scene.gd.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
## Loaded at run time: these use autoloads (Avatar, Localization), which a preload here would compile before.
var Town: GDScript
var TownEntry: GDScript
var Coffee: GDScript
var ParcelItems: GDScript
var P0: GDScript
const T0 := 1795392000000
const HOUR := 3600000
## C-672 (as C-671's test_cottage): the saves' folder, one per process. Every checkout of the project on a machine
## shares one user:// (app_userdata/SensenAvatar), so a fixed folder let another run (another worktree or session)
## empty or overwrite this run's saves mid-run. Removed again when the run ends.
var DIR := "user://test_parcel_coffee_%d" % OS.get_process_id()
const PARCEL := "p-3512001"
var checks := 0
var failures := 0

## A store that answers like the local stand-in but whose sends fail (no reply).
class DeadStore extends RefCounted:
	var inner: RefCounted
	func _init(inner_: RefCounted) -> void: inner = inner_
	func read() -> Dictionary: return inner.read()
	func send(_base: int, _commands: Array) -> Dictionary: return {"ok": false, "code": "NETWORK", "index": 0}

## The map's camera without the native map: records the flights asked of it.
class FakeCamera extends Control:
	var zoom := 14.0
	var flights: Array = []
	func stop() -> void: pass
	func fly_to(lon: float, lat: float, z: float) -> void: flights.append([lon, lat, z])

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	Town = load("res://scenes/dynamic_farm/parcel_town.gd")
	TownEntry = load("res://scenes/dynamic_farm/town_entry.gd")
	Coffee = load("res://modules/dynamic_farm/parcel_coffee.gd")
	ParcelItems = load("res://modules/dynamic_farm/parcel_items.gd")
	P0 = load("res://modules/p0/p0_logic.gd")
	_clean()
	_greet_states()
	_drink_states()
	_tiles()
	_items()
	await _greeting()
	await _greeting_refused()
	await _map_focus()
	_clean()
	DirAccess.remove_absolute(DIR)
	print("PARCEL_COFFEE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _clean() -> void:
	if not DirAccess.dir_exists_absolute(DIR): return
	for name in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(name))

func _state(bag: Dictionary, energy := 200, coffee_at: Variant = null) -> Dictionary:
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag, "welcomed_at": T0 - 30 * 86400000})
	s.energy = {"value": energy, "at": T0, "rested_on": null}
	if coffee_at != null: s.coffee_at = int(coffee_at)
	return s

## Jasmine's key: the server's order (the cooldown first, then a cup held), the time as P0Logic.span writes it.
func _greet_states() -> void:
	var rules := ParcelFarm.rules()
	_check(rules.coffee == {"item": "drink_coffee", "cooldown_seconds": 14400, "max_held": 1, "energy": 60}, "the shipped Coffee (SEN-C-628)")
	var take: Dictionary = Coffee.greet_state(rules, _state({}), T0)
	_check(take == {"text": "Take Coffee", "reason": "", "command": {"type": "claim_coffee"}}, "never claimed, none held: Take Coffee (%s)" % [take])
	var left: Dictionary = Coffee.greet_state(rules, _state({}, 200, T0 - 48 * 60000), T0)
	_check(left.reason == "Next Coffee in 3h 12m", "claimed 48 min ago: Next Coffee in 3h 12m (%s)" % left.reason)
	_check(Coffee.greet_state(rules, _state({}, 200, T0), T0 + 1).reason == "Next Coffee in 4h", "just claimed: Next Coffee in 4h")
	_check(Coffee.greet_state(rules, _state({}, 200, T0 - 4 * HOUR + 30000), T0).reason == "Next Coffee in 1m", "30 s left reads 1m (rounded up)")
	var held: Dictionary = Coffee.greet_state(rules, _state({"drink_coffee": 1}, 200, T0 - 5 * HOUR), T0)
	_check(held.reason == "Coffee in bag", "the cooldown over, a cup held: Coffee in bag (%s)" % held.reason)
	var both: Dictionary = Coffee.greet_state(rules, _state({"drink_coffee": 1}, 200, T0 - HOUR), T0)
	_check(both.reason == "Next Coffee in 3h", "the cooldown comes before a cup held, as the server refuses (%s)" % both.reason)
	_check(Coffee.greet_state(rules, _state({}, 200, T0 - 4 * HOUR), T0).reason == "", "exactly 4 h later: Take Coffee again")
	var bare := rules.duplicate()
	bare.coffee = {}
	_check(Coffee.greet_state(bare, _state({}), T0).is_empty(), "no Coffee in the rules: no key")

## The bag's key on a Coffee: the real gain, grey at full; nothing for another item; the caller's save never changes.
func _drink_states() -> void:
	var rules := ParcelFarm.rules()
	var mid := _state({"drink_coffee": 1}, 120)
	var before := mid.duplicate(true)
	var drink: Dictionary = Coffee.drink_state(rules, mid, "drink_coffee", T0)
	_check(drink == {"text": "Drink · +60 Energy", "reason": "", "gain": 60, "command": {"type": "drink_coffee"}}, "120/200: Drink · +60 Energy (%s)" % [drink])
	_check(Coffee.drink_state(rules, _state({"drink_coffee": 1}, 175), "drink_coffee", T0).text == "Drink · +25 Energy", "175/200: the real gain, +25")
	var full: Dictionary = Coffee.drink_state(rules, _state({"drink_coffee": 1}, 200), "drink_coffee", T0)
	_check(full.text == "Drink" and full.reason == "Energy full" and full.gain == 0, "full: grey Energy full (%s)" % [full])
	_check(Coffee.drink_state(rules, _state({"drink_coffee": 1}), "crop_carrot", T0).is_empty(), "another item: no Drink key")
	_check(Coffee.drink_state(rules, _state({}), "drink_coffee", T0).is_empty(), "none in the bag: no Drink key")
	# Energy regrows between the save's time and now: the key reads it settled (on a copy).
	var later: Dictionary = Coffee.drink_state(rules, mid, "drink_coffee", T0 + 41 * 240000)
	_check(later.text == "Drink · +39 Energy", "41 ticks later (161/200): +39 (%s)" % later.text)
	_check(mid == before, "reading the key leaves the save as it was")
	# C-629#5 ②: the server mirror's drink_refusal settles Energy on its own copy, not the caller's save.
	var probe := _state({"drink_coffee": 1}, 120)
	probe.energy.at = T0 - 10 * 240000
	var kept := probe.duplicate(true)
	var energy_before: Dictionary = probe.energy
	_check(ParcelFarm.drink_refusal(rules, probe, T0).code == "" and probe == kept and probe.energy == energy_before
		and is_same(probe.energy, energy_before), "drink_refusal leaves the caller's save and its Energy untouched")
	_check(ParcelFarm.drink_refusal(rules, _state({"drink_coffee": 1}, 200), T0).code == "ENERGY_FULL", "drink_refusal: full")

## The Energy card's Coffee tile, in Rest's place: in the bag, the cooldown, at Jasmine's.
func _tiles() -> void:
	var rules := ParcelFarm.rules()
	var icon: Texture2D = ParcelItems.icon_of("drink_coffee")
	var in_bag: Dictionary = Coffee.energy_tile(rules, _state({"drink_coffee": 1}, 0, T0 - HOUR), T0, icon)
	_check(in_bag == {"icon": icon, "label": "Coffee", "fact": "1 in bag", "guide": "Open bag", "go": "bag:coffee", "on": true},
		"a cup in the bag comes first (it can be drunk now): 1 in bag / Open bag (%s)" % [in_bag])
	var waiting: Dictionary = Coffee.energy_tile(rules, _state({}, 0, T0 - 105 * 60000), T0, icon)
	_check(waiting.fact == "Next in 2h 15m" and not waiting.on and waiting.guide == "" and waiting.go == "",
		"the cooldown: grey Next in 2h 15m, no guide (%s)" % [waiting])
	var free: Dictionary = Coffee.energy_tile(rules, _state({}, 0), T0, icon)
	_check(free.fact == "Free at Jasmine" and free.guide == "Show on map" and free.go == Coffee.GO_JASMINE and free.on,
		"at Jasmine's: Free at Jasmine / Show on map (%s)" % [free])
	var bare := rules.duplicate()
	bare.coffee = {}
	var none: Dictionary = Coffee.energy_tile(bare, _state({}), T0, icon)
	_check(none.label == "Coffee" and none.fact == "" and not none.on, "no Coffee in the rules: greyed, no line")
	var view := {"energy": {"value": 1, "max": 200, "next_in": 1000, "regen_ms": 240000}, "bag": {"slots": []}, "coins": 0}
	var facts: Dictionary = P0.energy_card(view, 2, "Till", true)
	Coffee.with_coffee_tile(facts, rules, _state({}, 1), T0, icon)
	_check(facts.tiles.map(func(t): return t.label) == ["Eat", "Cook", "Tea", "Coffee"] and facts.tiles[3].fact == "Free at Jasmine",
		"P0's card keeps Eat, Cook and Tea; the fourth tile is the Coffee (%s)" % [facts.tiles.map(func(t): return t.label)])
	var away: Dictionary = P0.energy_card(view, 2, "Till", false)
	Coffee.with_coffee_tile(away, rules, _state({}, 1), T0, icon)
	_check(away.tiles[1].fact == "At home" and away.tiles[3].fact == "Free at Jasmine", "away from home `At home` is only Cook's")

func _items() -> void:
	_check(ParcelItems.name_of("drink_coffee") == "Coffee", "the item is named Coffee")
	var icon: Texture2D = ParcelItems.icon_of("drink_coffee")
	_check(icon != null and icon == UiArt.item("coffee") and icon.get_width() == 128, "its icon is the new v3 item art (SEN-C-627), not P0's tea")

func _store_with(bag: Dictionary, coffee_at: Variant = null) -> RefCounted:
	var store := LocalStore.new(PARCEL, DIR)
	store.now_ms = func() -> int: return T0
	var s := ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": bag, "welcomed_at": T0})
	if coffee_at != null: s.coffee_at = int(coffee_at)
	store._save(s, 3)
	return store

func _open(store: RefCounted) -> Control:
	var town: Control = Town.open(root, Town.MARKET, store, PARCEL, DIR.path_join("met.json"))
	for i in 4: await process_frame
	return town

## The grey bar of an unavailable key (LOCK-10: neutral grey, secondary ink).
func _greyed(key: UiCommandButton) -> bool:
	var box := key.get_theme_stylebox(&"normal")
	var fill: Color = box.bg_color if (box is UiStyleBox or box is StyleBoxFlat) else Color.TRANSPARENT
	return fill == UiTokens.COLOR_DISABLED and key.get_theme_color(&"font_color") == UiTokens.COLOR_SECONDARY

## Her greeting: Trade still the one primary key, Coffee the secondary under it; take one, the cooldown greys it and
## counts down, a cup held after it, then Take Coffee again.
func _greeting() -> void:
	_clean()
	# A seed in the bag: her seed aid (C-197) stays out of this.
	var store := _store_with({"seed_carrot": 2})
	var town := await _open(store)
	var trade: UiCommandButton = town.keys.get("trade")
	var key: UiCommandButton = town.keys.get("coffee")
	_check(trade != null and key != null and trade.kind == UiCommandButton.Kind.PRIMARY and key.kind == UiCommandButton.Kind.SECONDARY
		and trade.get_index() == 0 and key.get_index() == 1 and town.card.content.get_child_count() == 2,
		"LOCK-16 (SEN-Q-976): Trade first and primary, Coffee one secondary key under it")
	_check(key.label == "Take Coffee" and key.reason == "" and key.sends and key.bar, "Take Coffee, a full-width key that sends (%s)" % key.text)
	_check(town.card.line == Town.LINES.intro, "her line is unchanged")
	key.activated.emit()
	await process_frame
	var saved: Dictionary = store.read().farm
	_check(int(saved.bag.get("drink_coffee", 0)) == 1 and int(saved.get("coffee_at", -1)) == T0, "the server's save: one Coffee, claimed now")
	_check(town.toast.current_text() == "Received Coffee ×1", "the existing toast names it: %s" % town.toast.current_text())
	key = town.keys.get("coffee")
	_check(key != null and key.reason == "Next Coffee in 4h" and _greyed(key), "the key greys with the cooldown: %s" % (key.text if key else "none"))
	var toast_before: String = town.toast.current_text()
	key.unavailable_pressed.emit(key.reason)
	await process_frame
	_check(key.has_meta(&"_ui_shake") and town.store.read().farm_version == 4,
		"a tap on the grey key shakes it and sends nothing (MS-02)")
	_check(town.toast.current_text() == toast_before, "…the key already says why: no toast")
	# The card open as time passes (the server's clock): the countdown follows it each second.
	town.server_offset += 48 * 60000
	town.refresh_coffee()
	_check(town.keys.coffee.reason == "Next Coffee in 3h 12m", "48 min on: Next Coffee in 3h 12m (%s)" % town.keys.coffee.reason)
	_check(town.has_node("CoffeeClock") and not (town.get_node("CoffeeClock") as Timer).is_stopped(), "a clock redraws it while the card is open")
	town.server_offset += 4 * HOUR
	town.refresh_coffee()
	_check(town.keys.coffee.reason == "Coffee in bag", "the cooldown over, the cup still in the bag: Coffee in bag (%s)" % town.keys.coffee.reason)
	town.close()
	await process_frame
	# Drunk elsewhere, back after the cooldown: Take Coffee again.
	var later := LocalStore.new(PARCEL, DIR)
	later.now_ms = func() -> int: return T0 + 5 * HOUR
	var tired: Dictionary = later.read().farm
	tired.energy = {"value": 100, "at": T0 + 5 * HOUR, "rested_on": null}
	later._save(ParcelFarm.normalize(tired), 4)
	var drunk: Dictionary = later.send(4, [{"type": "drink_coffee"}])
	_check(drunk.get("ok", false) and not drunk.farm.bag.has("drink_coffee"), "drunk (the bag's command)")
	town = await _open(later)
	_check(town.keys.coffee.label == "Take Coffee" and town.keys.coffee.reason == "", "4 h after the last, none held: Take Coffee again")
	town.close()
	await process_frame

## A refusal for a save that moved on redraws the key without a toast; a send that fails says so once and the key is back.
func _greeting_refused() -> void:
	_clean()
	var store := _store_with({"seed_carrot": 2})
	var town := await _open(store)
	_check(town.keys.coffee.reason == "", "Take Coffee")
	# Another device took the Coffee at the same version (the save moved on under this card).
	var moved: Dictionary = store.read().farm
	moved.bag["drink_coffee"] = 1
	store._save(ParcelFarm.normalize(moved), 3)
	var result: Dictionary = await town.claim_coffee()
	_check(not result.get("ok", true) and result.code == "COFFEE_HELD", "the server refuses: a cup held (%s)" % result.get("code"))
	_check(town.toast.current_text() == "" or not town.toast.current_text().contains("Try again"), "no Try again for a save moved on")
	_check(town.keys.coffee.reason == "Coffee in bag" and _greyed(town.keys.coffee), "the key redraws from the save answered: Coffee in bag")
	town.close()
	await process_frame
	_clean()
	var dead := DeadStore.new(_store_with({"seed_carrot": 2}))
	town = await _open(dead)
	var sent: Dictionary = await town.claim_coffee()
	_check(not sent.get("ok", true), "no reply")
	_check(town.toast.current_text() == "Couldn't take it. Try again.", "a failure says so once: %s" % town.toast.current_text())
	_check(town.keys.coffee.label == "Take Coffee" and town.keys.coffee.reason == "" and not town.busy, "the key is back, nothing counted")
	_check(not dead.read().farm.bag.has("drink_coffee") and not dead.read().farm.has("coffee_at"), "the save is as it was")
	town.close()
	await process_frame

## The Energy card's Show on map (LOCK-08): the farm asks, the map shown again opens Washington Square's card. Taken once.
func _map_focus() -> void:
	_check(not TownEntry.take_focus(), "nothing asked: the map opens as it was")
	TownEntry.request_focus()
	_check(TownEntry.focus_asked(), "the farm's ask waits for the map")
	_check(TownEntry.take_focus() and not TownEntry.take_focus(), "the ask is answered once")
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", true)
	var map: Control = (load("res://scenes/dynamic_farm/dynamic_farm_map.tscn") as PackedScene).instantiate()
	root.add_child(map)
	await process_frame
	var camera := FakeCamera.new()
	camera.size = Vector2(360, 800)
	map.add_child(camera)
	map._camera = camera
	map._entry.visible = true
	map._focus_town()
	_check(not map._entry.is_open() and camera.flights.is_empty(), "nothing asked: no card, no flight")
	# V-2237: back from the farm the iris opens first (the trip's way back); the ask waits for it, not lost.
	TownEntry.request_focus()
	map._travel.phase = map._travel.Phase.OPEN
	map._focus_town()
	_check(not map._entry.is_open() and camera.flights.is_empty() and TownEntry.focus_asked(),
		"while the iris opens: no card yet, the ask kept")
	map._suspended = true
	map._travel.phase = map._travel.Phase.IDLE
	map._focus_town()
	_check(not map._entry.is_open() and TownEntry.focus_asked(), "while the farm still covers the map: the ask kept")
	map._suspended = false
	map._focus_town()
	_check(map._entry.is_open() and not TownEntry.focus_asked(), "the map still: the card opens, the ask taken")
	_check(not camera.flights.is_empty() and camera.flights.back() == [TownEntry.LON, TownEntry.LAT, 14.0],
		"…flying to its pin, the zoom kept (%s)" % [camera.flights])
	_check(not map._opening and map.find_children("*", "ParcelTown", true, false).is_empty(), "nothing is entered")
	_check(map._pier == null or not map._pier.is_open(), "only that card")
	map.queue_free()
	await process_frame
	ProjectSettings.set_setting("sensen/dynamic_farm/own_farm", null)
