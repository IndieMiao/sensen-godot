extends SceneTree
## C-750: the dynamic farm's rules from the server (parcel_rules_source.gd), headless on a scripted server
## (ApiClient's transport):
## - unchanged: the bundled table, its version the SHA-256 of the file's bytes (the server's for the same file); a server
##   with the same version answers only it, nothing is downloaded or kept, every reader shows what it showed before;
## - a number changed on the server (a carrot seed 9 → 13, the barn's first price 600 → 750, SEN-C-776): the new version is
##   downloaded, kept, and every reader takes it at once (Jasmine's prices, the local judgement of a buy, the barn's price, the
##   outer gathering, the pizzeria's level, the rooms, the map's miniatures); asked again, nothing is downloaded;
## - the next run (offline): the kept copy before any server; a copy from another package's bundle or a broken one is
##   dropped and the bundled table used;
## - nothing usable (no network, 404 from an older server, 500, a bad version, rules that do not read as rules (the farm's,
##   the outer gathering's or the pizzeria's section), no client): the rules in use stay, nothing kept, no error;
## - the server back on the bundled version: the cache goes, the bundled table again.
const RulesSource := preload("res://modules/dynamic_farm/parcel_rules_source.gd")
const ParcelFarm := preload("res://modules/dynamic_farm/parcel_farm.gd")
const Gather := preload("res://modules/dynamic_farm/parcel_gather.gd")
const PizzaShop := preload("res://modules/dynamic_farm/pizza_shop.gd")
const BUNDLED := "res://assets/farm/data/dynamic_farm.json"
const DIR := "user://c750_rules_source"
const T0 := 1_765_500_000_000

var checks := 0
var failures := 0
## Loaded once the autoloads (Avatar) are up.
var MapScript: GDScript
var OutpostScript: GDScript
var RoomOnline: GDScript
var Miniatures: GDScript

## A scripted server: answers each GET /parcels/rules with `answer` (a Response), records the paths asked.
class Server extends RefCounted:
	var asked: Array = []
	var answer: ApiClient.Response
	var client: ApiClient
	func _init() -> void:
		client = ApiClient.new("https://example.test/v1", func(method: String, url: String, _h, _b) -> ApiClient.Response:
			asked.append(method + " " + url.trim_prefix("https://example.test/v1"))
			return answer)
	func says(status: int, json: Dictionary, ok := true) -> Server:
		answer = ApiClient.Response.new(ok, status, json, "" if ok else "request failed")
		return self

func _initialize() -> void: _run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("PASS " if ok else "FAIL ", label)

func _bundled() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(BUNDLED))

func _cache() -> String: return DIR + "/rules.json"

func _fresh_run() -> void:
	RulesSource.reset()
	RulesSource.cache_path = _cache()

func _kept() -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(_cache())) if FileAccess.file_exists(_cache()) else null

## What the player sees and what the client judges, from the rules in use.
func _seen() -> Dictionary:
	var r := ParcelFarm.rules()
	# SEN-C-776: the barn's price is its first building's coins (no priced blueprint any more).
	return {"seed_carrot": int(r.economy.buy_prices.seed_carrot), "barn": int(r.buildings.barn.coins),
		"respawn_ms": int(Gather.rules().respawn_ms), "pizza_level": int(PizzaShop.rules().min_level),
		"pizzeria_level": MapScript.pizzeria_level(), "room": RoomOnline.farm_room("sf-dynamic-farm-20261118-r4", "p-1"),
		"seats": OutpostScript.room_seats(), "minis": _minis()}

func _minis() -> Array:
	var m: Node = Miniatures.new()
	var out: Array = m.types.duplicate()
	m.free()
	return out

## A bag with `coins` buying one carrot seed, judged locally.
func _buy(coins: int) -> Dictionary:
	var farm := ParcelFarm.empty_state()
	farm.coins = coins
	return ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "buy", "item": "seed_carrot", "count": 1}], T0)

func _run() -> void:
	MapScript = load("res://scenes/dynamic_farm/dynamic_farm_map.gd")
	OutpostScript = load("res://scenes/dynamic_farm/parcel_outpost.gd")
	RoomOnline = load("res://modules/dynamic_farm/parcel_room_online.gd")
	Miniatures = load("res://modules/dynamic_farm/map/parcel_miniatures.gd")
	DirAccess.make_dir_recursive_absolute(DIR)
	if FileAccess.file_exists(_cache()): DirAccess.remove_absolute(_cache())
	_fresh_run()

	# ---- unchanged: the bundled table
	var bundled := _bundled()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(FileAccess.get_file_as_bytes(BUNDLED))
	var bundled_version := ctx.finish().hex_encode()
	_check(RulesSource.version() == bundled_version and RulesSource.bundled_version() == bundled_version,
		"the version in use is the SHA-256 of the bundled file's bytes")
	_check(RulesSource.raw() == bundled and not RulesSource.from_server(), "nothing fetched: the bundled table")
	_check(ParcelFarm.rules() == ParcelFarm.parse_rules(bundled), "ParcelFarm reads the bundled table as before")
	var before := _seen()
	_check(before.seed_carrot == 9 and before.barn == 600, "bundled: a carrot seed 9, the barn's blueprint 600")
	_check(before.room == "df-farm:sf:p-1" and before.seats == ["seat_stool_1"] and not before.minis.is_empty(),
		"bundled: the rooms and the miniatures as before")
	_check(_buy(10).ok, "bundled: 10 coins buy a 9-coin seed")

	var server := Server.new().says(200, {"version": bundled_version})
	var gen := RulesSource.generation
	var changed: bool = await RulesSource.sync(server.client)
	_check(server.asked == ["GET /parcels/rules?have=" + bundled_version], "the client asks with the version it has")
	_check(not changed and RulesSource.generation == gen and _kept() == null, "the same version: nothing downloaded or kept")
	_check(_seen() == before, "the same version: every reader shows what it showed")

	# ---- a number changed on the server
	var served := _bundled()
	served.economy.buy_prices.seed_carrot = 13.0
	served.buildings.barn.coins = 750.0
	served.economy.gather.respawn_seconds = float(served.economy.gather.respawn_seconds) + 60.0
	served.pizza.min_level = 3.0
	served.online.rooms[_room_index(served)].seats = ["seat_stool_1", "seat_stool_2"]
	served.map_mini.types = ["cottage"]
	var v2 := "ab".repeat(32)
	server.says(200, {"version": v2, "rules": served})
	changed = await RulesSource.sync(server.client)
	var now := _seen()
	_check(changed and RulesSource.version() == v2 and RulesSource.from_server(), "a new version: taken")
	_check(now.seed_carrot == 13 and now.barn == 750, "Jasmine's seed and the barn's blueprint show the server's prices")
	_check(not _buy(10).ok and _buy(10).code == "NOT_ENOUGH_COINS" and int(_buy(10).detail.need) == 13 and _buy(13).ok,
		"the local judgement of a buy uses the server's price (as the server)")
	_check(now.respawn_ms == before.respawn_ms + 60000 and now.pizza_level == 3 and now.pizzeria_level == 3,
		"gathering and the pizzeria follow the server's table")
	_check(now.seats == ["seat_stool_1", "seat_stool_2"] and now.minis == ["cottage"], "the rooms and the miniatures follow it")
	_check(Array(ParcelFarm.rules().buildings.keys()) == Array(bundled.buildings.keys()), "the table keeps the server's order")
	var kept = _kept()
	_check(kept is Dictionary and kept.version == v2 and kept.bundle == bundled_version and kept.rules == served,
		"kept on this phone with its version and the bundle it came over")
	server.asked.clear()
	server.says(200, {"version": v2})
	gen = RulesSource.generation
	changed = await RulesSource.sync(server.client)
	_check(server.asked == ["GET /parcels/rules?have=" + v2] and not changed and RulesSource.generation == gen,
		"asked again: the kept version goes, nothing downloaded")

	# ---- the next run, offline
	_fresh_run()
	_check(RulesSource.version() == bundled_version, "a new run reads nothing kept before start()")
	RulesSource.start()
	_check(RulesSource.version() == v2 and _seen().seed_carrot == 13 and _seen().barn == 750,
		"the next run: the kept server copy before any server answers")
	changed = await RulesSource.sync(Server.new().says(0, {}, false).client)
	_check(not changed and _seen().seed_carrot == 13 and _kept() is Dictionary, "no network: the kept copy stays")

	# ---- nothing usable: the rules in use stay
	var bad_rules := _bundled()
	bad_rules.version = 2.0
	var no_buildings := _bundled()
	no_buildings.erase("buildings")
	var bad_gather := _bundled()
	bad_gather.economy.gather.respawn_seconds = 0.0
	var bad_pizza := _bundled()
	bad_pizza.pizza.erase("ingredients")
	for answer in [[404, {"code": "NOT_FOUND"}], [500, {}], [200, {}], [200, {"version": "v3"}], [200, {"version": "AB".repeat(32), "rules": served}],
			[200, {"version": "cd".repeat(32)}], [200, {"version": "cd".repeat(32), "rules": "x"}],
			[200, {"version": "cd".repeat(32), "rules": bad_rules}], [200, {"version": "cd".repeat(32), "rules": no_buildings}],
			[200, {"version": "cd".repeat(32), "rules": bad_gather}], [200, {"version": "cd".repeat(32), "rules": bad_pizza}]]:
		gen = RulesSource.generation
		changed = await RulesSource.sync(Server.new().says(answer[0], answer[1]).client)
		_check(not changed and RulesSource.version() == v2 and RulesSource.generation == gen and _seen().seed_carrot == 13
			and _kept().version == v2, "unusable answer %s: the rules in use stay" % JSON.stringify(answer).left(60))
	changed = await RulesSource.sync(null)
	_check(not changed and RulesSource.version() == v2, "no client: nothing asked")

	# ---- a kept copy that does not fit
	for broken in ["{", JSON.stringify({"format": 1, "version": v2, "bundle": "0".repeat(64), "rules": served}),
			JSON.stringify({"format": 2, "version": v2, "bundle": bundled_version, "rules": served}),
			JSON.stringify({"format": 1, "version": v2, "bundle": bundled_version, "rules": bad_rules})]:
		var f := FileAccess.open(_cache(), FileAccess.WRITE)
		f.store_string(broken)
		f.close()
		_fresh_run()
		RulesSource.start()
		_check(RulesSource.version() == bundled_version and _seen() == before and not FileAccess.file_exists(_cache()),
			"a kept copy that does not fit (%s): dropped, the bundled table" % broken.left(40))

	# ---- the server back on the bundled version
	_fresh_run()
	var back := Server.new().says(200, {"version": v2, "rules": served})
	await RulesSource.sync(back.client)
	_check(_seen().seed_carrot == 13, "the server's copy again")
	back.says(200, {"version": bundled_version, "rules": bundled})
	changed = await RulesSource.sync(back.client)
	_check(changed and RulesSource.version() == bundled_version and not RulesSource.from_server() and _seen() == before
		and not FileAccess.file_exists(_cache()), "the server back on the bundled version: the cache goes, the bundled table")

	RulesSource.reset()
	if FileAccess.file_exists(_cache()): DirAccess.remove_absolute(_cache())
	DirAccess.remove_absolute(DIR)
	print("RULES_SOURCE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures > 0 else 0)

func _room_index(rules: Dictionary) -> int:
	for i in rules.online.rooms.size():
		if str(rules.online.rooms[i].get("id", "")) == "df-post:washington_square": return i
	return -1
