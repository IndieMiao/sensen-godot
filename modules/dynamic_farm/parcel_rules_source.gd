extends RefCounted
## C-750 (owner SEN-Q-1201: rules come from the server): where the client's dynamic farm rules come from. Every reader of
## the rules table (ParcelFarm.rules, ParcelGather, PizzaShop, the rooms, the map's miniatures and pizzeria) reads raw()
## here instead of the bundled assets/farm/data/dynamic_farm.json, so what the client shows and judges locally follows
## the server's own table without a new package. The server always judges by its own file (server rules.ts
## loadPublishedRules); this only keeps the client's copy the same.
## - Version: the SHA-256 of the rules file's bytes, the server's and the bundled one's alike (an unchanged file needs no
##   download).
## - sync(client), after sign-in (dynamic_farm_map.gd): GET /parcels/rules?have=<version in use>. The server answers only
##   the version when it is the same, else {version, rules}. Rules that read as rules (ParcelFarm.parse_rules) are kept
##   in CACHE_PATH and used from then on; the bundled version again drops the cache.
## - start(), when the map opens: the kept copy is used before the server is asked, if it was fetched while this package's
##   own bundled rules were in it (a new package starts from its own until the server says otherwise) and still reads as
##   rules; anything else drops it. Until start() (tests, packages without the map) only the bundled rules are read.
## - Nothing fetched (no network, an error, an older server without the route, a malformed answer): the rules in use stay,
##   the bundled ones or the last kept. Nothing is shown and nothing waits on it.
## Rules that need new code to show (new buildings, new systems) are the minimum version gate's (C-749), not this.

const BUNDLED_PATH := "res://assets/farm/data/dynamic_farm.json"
const CACHE_PATH := "user://dynamic_farm_rules.json"
const ROUTE := "/parcels/rules"
## The cache file's own layout; another one is dropped.
const CACHE_FORMAT := 1
const ParcelFarmPath := "res://modules/dynamic_farm/parcel_farm.gd"
const GatherPath := "res://modules/dynamic_farm/parcel_gather.gd"
const PizzaShopPath := "res://modules/dynamic_farm/pizza_shop.gd"

## Tests point these elsewhere (and reset()).
static var bundled_path := BUNDLED_PATH
static var cache_path := CACHE_PATH
## Grows whenever the rules in use change (a kept server copy taken at start(), a new one from sync()): readers keeping a
## parsed copy (ParcelFarm, ParcelGather, PizzaShop) parse again.
static var generation := 0

static var _raw: Dictionary = {}
static var _version := ""
static var _loaded := false
static var _started := false
static var _bundled_version := ""

## The rules table in use, as read from its JSON (numbers are floats); {} when even the bundled file is missing or
## malformed. Shared: readers copy before changing anything.
static func raw() -> Dictionary:
	if not _loaded: _use_bundled()
	return _raw

## The version of the rules in use (see above).
static func version() -> String:
	raw()
	return _version

## Whether the rules in use are a server copy other than this package's own.
static func from_server() -> bool:
	return version() != bundled_version()

## The SHA-256 of the bundled rules file's bytes; "" without one.
static func bundled_version() -> String:
	if _bundled_version.is_empty() and FileAccess.file_exists(bundled_path):
		_bundled_version = FileAccess.get_sha256(bundled_path)
	return _bundled_version

## Takes the copy an earlier sync() kept, if it still fits this package (see above). Once per run; sync() calls it too.
static func start() -> void:
	if _started: return
	_started = true
	if not FileAccess.file_exists(cache_path): return
	var parser := JSON.new()   # quietly: a broken file is only dropped
	var kept = parser.data if parser.parse(FileAccess.get_file_as_string(cache_path)) == OK else null
	if not kept is Dictionary or kept.get("format") != float(CACHE_FORMAT) or kept.get("bundle") != bundled_version() \
			or not is_version(kept.get("version")) or not kept.get("rules") is Dictionary or not valid(kept.rules):
		_drop_cache()
		return
	if kept.version == bundled_version():
		_drop_cache()
		return
	_adopt(kept.rules, kept.version)

## Asks the server for its rules, sending the version in use; true when the rules in use changed. Never raises or waits
## beyond the client's own timeout; whatever goes wrong keeps the rules in use.
static func sync(client: ApiClient) -> bool:
	if client == null: return false
	start()
	var have := version()
	var r: ApiClient.Response = await client.request("GET", ROUTE + "?have=" + have.uri_encode())
	if r == null or not r.is_success(): return false
	var v = r.json.get("version")
	if not is_version(v) or v == version(): return false
	if v == bundled_version():
		_drop_cache()
		_use_bundled()
		generation += 1
		return true
	var rules = r.json.get("rules")
	if not rules is Dictionary or not valid(rules): return false
	_keep(v, rules)
	_adopt(rules, v)
	return true

## A rules version: 64 lower-case hex digits.
static func is_version(v: Variant) -> bool:
	if not v is String or (v as String).length() != 64: return false
	for c in (v as String):
		if not "0123456789abcdef".contains(c): return false
	return true

## Whether `rules` reads as the farm's rules (the same checks the bundled file passes): the farm's own, the outer gathering
## (`economy.gather`) and, when there is one, the pizzeria (`pizza`).
static func valid(rules: Variant) -> bool:
	if not rules is Dictionary or load(ParcelFarmPath).parse_rules(rules).is_empty(): return false
	var economy = rules.get("economy")
	if not economy is Dictionary or load(GatherPath).parse(economy.get("gather")).is_empty(): return false
	return not rules.has("pizza") or not load(PizzaShopPath).parse_rules(rules).is_empty()

## Tests: back to the bundled rules at BUNDLED_PATH, nothing started; the cache file stays.
static func reset() -> void:
	bundled_path = BUNDLED_PATH
	cache_path = CACHE_PATH
	_raw = {}
	_version = ""
	_loaded = false
	_started = false
	_bundled_version = ""
	generation += 1

static func _use_bundled() -> void:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(bundled_path)) if FileAccess.file_exists(bundled_path) else null
	_raw = parsed if parsed is Dictionary else {}
	_version = bundled_version()
	_loaded = true

static func _adopt(rules: Dictionary, v: String) -> void:
	_raw = rules
	_version = v
	_loaded = true
	generation += 1

## Written whole to a side file, then moved over the cache: a crash midway leaves the old one or none.
static func _keep(v: String, rules: Dictionary) -> void:
	var side := cache_path + ".part"
	var f := FileAccess.open(side, FileAccess.WRITE)
	if f == null: return
	# Keys in the server's order (lists such as the buildings read in it), numbers in full.
	f.store_string(JSON.stringify({"format": CACHE_FORMAT, "version": v, "bundle": bundled_version(), "rules": rules}, "", false, true))
	f.close()
	if DirAccess.rename_absolute(side, cache_path) != OK: DirAccess.remove_absolute(side)

static func _drop_cache() -> void:
	if FileAccess.file_exists(cache_path): DirAccess.remove_absolute(cache_path)
