extends RefCounted
## The bag's new-item dot (C-185 P-01, C-186), one rule for the farm's bag and the cottage's (C-358): which items the bag
## held when it was last opened, per parcel on this device; an item whose count grew since carries the `badge/unread`
## dot until the bag is opened again, on the farm or in the cottage (one record). Local only, never in the save.

const PATH := "user://dynamic_farm_local/bag_seen.json"

## The items of `bag` whose count grew since a bag of parcel `parcel` was last opened (none recorded: every item, once
## per device), as id -> true; records the counts now in `path`. The dots stay for this opening.
static func take_fresh(path: String, parcel: String, bag: Dictionary) -> Dictionary:
	var all := _read(path)
	var fresh := _fresh(all.get(parcel), bag)
	var counts := {}
	for id: String in bag:
		if int(bag[id]) > 0: counts[id] = int(bag[id])
	all[parcel] = counts
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(all))
		file.close()
	return fresh

## SEN-C-816: what take_fresh would mark now, recording nothing (the Bag end's dot and the page it opens on ask before
## the bag opens).
static func peek_fresh(path: String, parcel: String, bag: Dictionary) -> Dictionary:
	return _fresh(_read(path).get(parcel), bag)

static func _read(path: String) -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return raw if raw is Dictionary else {}

static func _fresh(seen: Variant, bag: Dictionary) -> Dictionary:
	var fresh := {}
	for id: String in bag:
		var n := int(bag[id])
		if n > 0 and n > int(seen.get(id, 0) if seen is Dictionary else 0): fresh[id] = true
	return fresh
