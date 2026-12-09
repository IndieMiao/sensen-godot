extends RefCounted
## The in-game phone's record on this device (C-107), per parcel: the task last seen in the drop-down or a phone (a newer
## current task marks the task and phone buttons, `badge/notify`, until it is seen) and the rows last counted done
## (ParcelTasks.done_count's `reached`). {block_id: {seen, reached}}; an older install kept the seen task alone. Local
## only, never in the save. SEN-C-598: the farm (ParcelFarming) and the phone button away from it (phone_key.gd) keep the
## same record, so a task seen in one place is seen in all.

const PATH := "user://dynamic_farm_local/phone.json"

## {seen, reached} for `block_id` in the record at `path` ("" and 0 when it has none).
static func read(path: String, block_id: String) -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var entry = raw.get(block_id) if raw is Dictionary else null
	if entry is Dictionary: return {"seen": str(entry.get("seen", "")), "reached": int(entry.get("reached", 0))}
	if entry is String: return {"seen": entry, "reached": 0}
	return {"seen": "", "reached": 0}

## Keeps `block_id`'s entry; the other parcels' stay as they are.
static func write(path: String, block_id: String, seen: String, reached: int) -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var all: Dictionary = raw if raw is Dictionary else {}
	all[block_id] = {"seen": seen, "reached": reached}
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(all))
		file.close()
