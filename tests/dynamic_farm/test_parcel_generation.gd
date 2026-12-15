extends SceneTree
## C-751 (R49): a wiped save carries a new generation; this device then clears the parcel's guide marks (the phone's tasks,
## the keepers met, the bag's and the Blueprints page's seen counts, the parcel's pizza shift, the first-time cooking hand)
## before the reply is used, and records the generation. Another parcel's marks stay. The same generation as last seen,
## and every save before a wipe (none recorded, no generation), changes nothing and writes nothing. Both ways in: the
## remote store's replies and the map's GET /parcels/mine (claim_api.gd).
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_generation.gd
const Generation = preload("res://modules/dynamic_farm/parcel_generation.gd")
const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
const BagSeen = preload("res://modules/dynamic_farm/parcel_bag_seen.gd")
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const ClaimApi = preload("res://modules/dynamic_farm/map/claim_api.gd")
## One folder per process (as test_parcel_coins: every checkout on a machine shares one user://).
var DIR := "user://test_parcel_generation_%d" % OS.get_process_id()
const MINE := "p-gen-1"
const OTHER := "p-gen-2"
const DATASET := "sf-dynamic-farm-20261118-r4"
## What the pizza page keeps per parcel (pizza_shift.gd: the pizza, the shift, the moment its customer started ordering).
const PIZZA_FILES := [".json", ".shift.json", ".talk.json"]
var checks := 0
var failures := 0

func _initialize() -> void: _run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	# The records it clears are the ones the farm, the town, the kitchen and the pizza shop keep.
	_check(Generation.PER_PARCEL == [PhoneSeen.PATH, load("res://scenes/dynamic_farm/parcel_town.gd").MET_PATH, BagSeen.PATH,
		load("res://scenes/dynamic_farm/parcel_farming.gd").BLUEPRINTS_SEEN_PATH], "the per-parcel records are the scenes' own")
	_check(Generation.COOK_SEEN == load("res://scenes/dynamic_farm/cottage_kitchen_ui.gd").SEEN_PATH, "the cooking hand's record")
	_check(Generation.PIZZA_DIR == load("res://scenes/dynamic_farm/pizza_shift.gd").SNAPSHOT_DIR, "the pizza shift's folder")
	for bad in [null, 0, -1, 1.5, "2", true, 1 << 31]: _check(Generation.of({"generation": bad}) == 0, "not a generation: %s" % str(bad))
	_check(Generation.of({"generation": 3}) == 3 and Generation.of({"generation": 3.0}) == 3 and Generation.of({}) == 0 and Generation.of(null) == 0, "of")

	_clean()
	Generation.record_path = DIR.path_join("generation.json")
	Generation.per_parcel = ["phone.json", "town.json", "bag_seen.json", "blueprints_seen.json"].map(func(n): return DIR.path_join(n))
	Generation.cook_seen = DIR.path_join("cook_seen.cfg")
	Generation.pizza_dir = DIR.path_join("pizza_shift")
	Generation.forget()

	_marks()
	var before := _files()
	_check(not Generation.seen({"v": 1, "coins": 5}, MINE), "a save never wiped: nothing cleared")
	_check(not Generation.seen({"v": 1, "generation": 0}, MINE), "generation 0 reads as never wiped")
	_check(_files() == before and not FileAccess.file_exists(Generation.record_path), "nothing written for a save before any wipe")

	_check(Generation.seen({"v": 1, "generation": 1}, MINE), "a new generation clears")
	for path: String in Generation.per_parcel:
		var all: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		_check(not all.has(MINE) and all.has(OTHER), "%s: this parcel's entry gone, the other's kept" % path.get_file())
	_check(PhoneSeen.read(Generation.per_parcel[0], MINE) == {"seen": "", "reached": 0}, "the phone's tasks start over")
	for suffix in PIZZA_FILES:
		_check(not FileAccess.file_exists(Generation.pizza_dir.path_join(MINE + suffix)), "this parcel's pizza shift gone: %s" % suffix)
		_check(FileAccess.file_exists(Generation.pizza_dir.path_join(OTHER + suffix)), "the other parcel's pizza shift kept: %s" % suffix)
	_check(not FileAccess.file_exists(Generation.cook_seen), "the first-time cooking hand shows again")
	_check(Generation.known(MINE) == 1 and Generation.known(OTHER) == 0, "the generation is recorded for this parcel")

	# Seen once: the farm teaching itself again from now on is not undone on the next reply, here or after a restart.
	_marks()
	before = _files()
	_check(not Generation.seen({"v": 1, "generation": 1}, MINE), "the same generation again: nothing cleared")
	Generation.forget()
	_check(not Generation.seen({"v": 1, "generation": 1}, MINE), "the same generation read back from the record")
	_check(_files() == before, "marks made after the wipe stay")
	_check(Generation.seen({"v": 1, "generation": 2}, MINE), "the next wipe clears again")

	# The remote store's replies and the map's read go through it, before the farm is used.
	_marks()
	Generation.forget()
	var reply := {"parcel": {"parcel_id": MINE, "dataset_version": DATASET, "farm_version": 7, "farm": {"v": 1, "coins": 0, "generation": 3}},
		"server_time": 1}
	var store := RemoteStore.new(ApiClient.new("https://fake.invalid/v1", func(_m, _u, _h, _b): return ApiClient.Response.new(true, 200, reply)),
		MINE, DATASET)
	var read: Dictionary = await store.read()
	_check(read.ok and int(read.farm.generation) == 3 and Generation.known(MINE) == 3, "the remote store's read records the generation")
	_check(not JSON.parse_string(FileAccess.get_file_as_string(Generation.per_parcel[0])).has(MINE), "and cleared the marks first")
	_marks()
	reply.parcel.farm.generation = 4
	var api := ClaimApi.new(ApiClient.new("https://fake.invalid/v1", func(_m, _u, _h, _b): return ApiClient.Response.new(true, 200, reply)), DATASET)
	var mine: Dictionary = await api.mine()
	_check(mine.ok and Generation.known(MINE) == 4 and not JSON.parse_string(FileAccess.get_file_as_string(Generation.per_parcel[1])).has(MINE),
		"the map's read of the own parcel clears too")
	reply.parcel.parcel_id = OTHER
	reply.parcel.farm.erase("generation")
	_marks()
	before = _files()
	await api.mine()
	_check(_files() == before and Generation.known(OTHER) == 0, "a save before any wipe through the map: nothing changes")

	Generation.record_path = Generation.RECORD
	Generation.per_parcel = Generation.PER_PARCEL
	Generation.cook_seen = Generation.COOK_SEEN
	Generation.pizza_dir = Generation.PIZZA_DIR
	Generation.forget()
	_clean()
	print("PARCEL_GENERATION checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## Every record with an entry for both parcels, both parcels' pizza shifts and the cooking hand.
func _marks() -> void:
	var entry := {MINE: {"seen": "sell", "reached": 4}, OTHER: {"seen": "feed", "reached": 2}}
	for path: String in Generation.per_parcel: _write(path, JSON.stringify(entry))
	for id in [MINE, OTHER]:
		_write(Generation.pizza_dir.path_join(id + ".json"), JSON.stringify({"order_id": 3}))
		_write(Generation.pizza_dir.path_join(id + ".shift.json"), JSON.stringify({"shift": 1}))
		_write(Generation.pizza_dir.path_join(id + ".talk.json"), JSON.stringify({"order_id": 3, "at_ms": 8000, "first_ms": 8000}))
	var cfg := ConfigFile.new()
	cfg.set_value("seen", "chop", true)
	cfg.save(Generation.cook_seen)

func _files() -> Dictionary:
	var out := {}
	for path: String in Generation.per_parcel + [Generation.cook_seen]:
		out[path] = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else null
	for id in [MINE, OTHER]:
		for suffix in PIZZA_FILES:
			var path: String = Generation.pizza_dir.path_join(id + suffix)
			out[path] = FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else null
	return out

func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _clean() -> void:
	for dir in [DIR.path_join("pizza_shift"), DIR]:
		if not DirAccess.dir_exists_absolute(dir): continue
		for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
		DirAccess.remove_absolute(dir)
