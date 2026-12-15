extends RefCounted
## C-751 (R49, the dynamic farm plan's final version §15; the owner on SEN-Q-1164 and SEN-Q-1201): old saves are wiped
## once, the claim and the wardrobe kept, and the new save carries a generation (`farm.generation`, 1 the first time;
## server/src/ops/farm_wipe.ts). This device's first-time teaching for a parcel is kept here per parcel, outside the save,
## so after a wipe it would still say "seen" for a farm that starts over. Every reply of the player's own parcel save
## (parcel_farm_remote_store.gd, and the map's GET /parcels/mine in claim_api.gd) passes `seen`: when its generation is not
## the one this device last saw for that parcel (none recorded reads as 0, as a save that was never wiped), the parcel's
## guide marks are cleared before the reply is used:
##   - the phone's task last seen and rows counted done (parcel_phone_seen.gd), so the guide and its tasks start over;
##   - the keepers met (Jasmine's coins introduction; parcel_town.gd MET_PATH);
##   - the bag's and the Blueprints page's seen counts (parcel_bag_seen.gd, parcel_farming.gd), so new items get their dot;
##   - this parcel's pizza shift kept on the device (pizza_shift.gd SNAPSHOT_DIR: the pizza, the shift and the moment its
##     customer started ordering, `.talk.json`), whose order the wiped save no longer has: the new save numbers its orders
##     from 1 again, so a kept moment would land on a new order with the same number (C-751 review V-2767, SEN-C-863);
##   - the first-time cooking hand (cottage_kitchen_ui.gd SEEN_PATH, one record for the device).
## The same generation as last seen (and every save before a wipe: 0 and none recorded) changes nothing and writes nothing.
## Local only, never in the save.

const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
const BagSeen = preload("res://modules/dynamic_farm/parcel_bag_seen.gd")

## {block_id: generation} this device last saw.
const RECORD := "user://dynamic_farm_local/generation.json"
## The records kept per parcel ({block_id: ...}); the parcel's entry goes.
const PER_PARCEL := [PhoneSeen.PATH, "user://dynamic_farm_local/town.json", BagSeen.PATH, "user://dynamic_farm_local/blueprints_seen.json"]
const COOK_SEEN := "user://dynamic_farm_cook_seen.cfg"
const PIZZA_DIR := "user://pizza_shift"
const MAX_GENERATION := (1 << 31) - 1

## Where the records are (tests point them at their own folder; `forget` drops what was read).
static var record_path := RECORD
static var per_parcel: Array = PER_PARCEL
static var cook_seen := COOK_SEEN
static var pizza_dir := PIZZA_DIR
static var _known = null

## The save's generation: a whole number from 1, or 0 (never wiped, or not a save).
static func of(farm: Variant) -> int:
	if not farm is Dictionary: return 0
	var g = farm.get("generation")
	if not (g is int or g is float) or float(g) != floorf(float(g)) or float(g) < 1 or float(g) > MAX_GENERATION: return 0
	return int(g)

## The generation this device last saw for `block_id` (0 when none recorded).
static func known(block_id: String) -> int:
	return int(_record().get(block_id, 0))

## A reply's save `farm` of the player's own parcel `block_id`: clears the parcel's guide marks when its generation is new
## to this device and records it. Returns whether it cleared.
static func seen(farm: Variant, block_id: String) -> bool:
	if block_id == "" or not farm is Dictionary: return false
	var now := of(farm)
	if now == known(block_id): return false
	clear(block_id)
	var all: Dictionary = _record().duplicate()
	all[block_id] = now
	_write(record_path, all)
	_known = all
	return true

## Clears `block_id`'s guide marks on this device (the list above).
static func clear(block_id: String) -> void:
	for path: String in per_parcel:
		var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		if raw is Dictionary and (raw as Dictionary).has(block_id):
			(raw as Dictionary).erase(block_id)
			_write(path, raw)
	var name := block_id.validate_filename()
	for file in [name + ".json", name + ".shift.json", name + ".talk.json"]:
		var path := pizza_dir.path_join(file)
		if FileAccess.file_exists(path): DirAccess.remove_absolute(path)
	if FileAccess.file_exists(cook_seen): DirAccess.remove_absolute(cook_seen)

## Drops what was read of the record (tests, or another folder).
static func forget() -> void:
	_known = null

static func _record() -> Dictionary:
	if _known == null:
		var raw = JSON.parse_string(FileAccess.get_file_as_string(record_path)) if FileAccess.file_exists(record_path) else null
		_known = {}
		if raw is Dictionary:
			for id in raw:
				if id is String and of({"generation": raw[id]}) > 0: _known[id] = int(raw[id])
	return _known

static func _write(path: String, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null: return
	file.store_string(JSON.stringify(value))
	file.close()
