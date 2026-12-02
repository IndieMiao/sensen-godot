extends RefCounted
## The bag's new-item dot (C-185 P-01, C-186), one rule for the farm's bag and the cottage's (C-358): which items the bag
## held when it was last opened, per parcel on this device; an item whose count grew since carries the `badge/unread`
## dot until the bag is opened again, on the farm or in the cottage (one record). Local only, never in the save.

const PATH := "user://dynamic_farm_local/bag_seen.json"

## The items of `bag` whose count grew since a bag of parcel `parcel` was last opened (none recorded: every item, once
## per device), as id -> true; records the counts now in `path`. The dots stay for this opening.
static func take_fresh(path: String, parcel: String, bag: Dictionary) -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var all: Dictionary = raw if raw is Dictionary else {}
	var seen = all.get(parcel)
	var counts := {}
	var fresh := {}
	for id: String in bag:
		var n := int(bag[id])
		if n <= 0: continue
		counts[id] = n
		if n > int(seen.get(id, 0) if seen is Dictionary else 0): fresh[id] = true
	all[parcel] = counts
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(all))
		file.close()
	return fresh
