class_name LocalOutfitStore
extends RefCounted

var base_dir: String = "user://avatar"

func save_outfit(user_id: String, config: AvatarConfig) -> Error:
	var err := DirAccess.make_dir_recursive_absolute(base_dir)
	if err != OK and err != ERR_ALREADY_EXISTS:
		return err
	var f := FileAccess.open(_path_for(user_id), FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(config.to_json_text())
	f.close()
	_remove(_unconfirmed_path(user_id))
	return OK

func load_outfit(user_id: String) -> AvatarConfig:
	var path := _path_for(user_id)
	if not FileAccess.file_exists(path):
		return null
	var cfg := AvatarConfig.from_json_text(FileAccess.get_file_as_string(path))
	if cfg == null:
		push_warning("OutfitStore: 存档损坏，备份并回退默认: %s" % path)
		var dir := DirAccess.open(base_dir)
		if dir:
			var rename_err := dir.rename(path.get_file(), path.get_file() + ".corrupt")
			if rename_err != OK:
				push_error("OutfitStore: 损坏存档备份失败 err=%d path=%s" % [rename_err, path])
		else:
			push_error("OutfitStore: 无法打开目录备份损坏存档: %s" % base_dir)
	return cfg

## Whether this user has saved an outfit here (else load_outfit gives null and the default look is worn).
func has_outfit(user_id: String) -> bool:
	return FileAccess.file_exists(_path_for(user_id))

## SEN-C-508: the on-demand pack parts this user owns, as the server last said (AvatarService.set_owned_parts): a
## sorted id list, {"version": 1, "owned": [...]}. Missing or malformed: none.
func save_owned(user_id: String, ids: Array) -> Error:
	var err := DirAccess.make_dir_recursive_absolute(base_dir)
	if err != OK and err != ERR_ALREADY_EXISTS:
		return err
	var f := FileAccess.open(_owned_path(user_id), FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify({"version": 1, "owned": ids}))
	f.close()
	return OK

func load_owned(user_id: String) -> Array[String]:
	var out: Array[String] = []
	var path := _owned_path(user_id)
	if not FileAccess.file_exists(path): return out
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("version") != 1.0 or not data.get("owned") is Array: return out
	for id in data.owned:
		if id is String: out.append(id)
	return out

## SEN-C-562: a look saved here before the saves were kept per account (under the signed-out id) whose account is not
## known: handed to the first account signed in on this phone (hand_over), it is worn until that account's server look
## comes (Avatar.has_own_outfit is false for it); a save by the player, or the server's look taken, confirms it.
func is_unconfirmed(user_id: String) -> bool:
	return FileAccess.file_exists(_unconfirmed_path(user_id))

## SEN-C-562: `from`'s saved look and owned parts become `to`'s, unconfirmed (is_unconfirmed); where `to` already has
## its own, `from`'s are put aside (`.unclaimed`, never read) instead. Either way `from` has none after, so no other
## account gets them.
func hand_over(from: String, to: String) -> void:
	if from == to or not has_outfit(from): return
	var keep := not has_outfit(to)
	_move(_path_for(from), _path_for(to) if keep else _path_for(from) + ".unclaimed")
	var owned := _owned_path(from)
	if FileAccess.file_exists(owned):
		_move(owned, _owned_path(to) if keep and not FileAccess.file_exists(_owned_path(to)) else owned + ".unclaimed")
	_remove(_unconfirmed_path(from))
	if keep and has_outfit(to):
		var f := FileAccess.open(_unconfirmed_path(to), FileAccess.WRITE)
		if f != null: f.close()

## SEN-C-574: hand_over only the first time an account is signed in on this phone after the saves became per account:
## the look saved before then goes to that account; a look saved later while signed out stays the signed-out one's,
## and a later account starts from its own, its server's or the default look. Marked done even with nothing to hand.
func hand_over_once(from: String, to: String) -> void:
	if FileAccess.file_exists(_handed_over_path()): return
	hand_over(from, to)
	var err := DirAccess.make_dir_recursive_absolute(base_dir)
	if err != OK and err != ERR_ALREADY_EXISTS: return
	var f := FileAccess.open(_handed_over_path(), FileAccess.WRITE)
	if f != null: f.close()

## Whether hand_over_once has been done on this phone.
func handed_over() -> bool:
	return FileAccess.file_exists(_handed_over_path())

func _handed_over_path() -> String:
	return base_dir.path_join("signed_out_handed_over")

static func _move(from: String, to: String) -> void:
	_remove(to)
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(from), ProjectSettings.globalize_path(to)) != OK:
		push_warning("OutfitStore: could not move %s to %s" % [from, to])

static func _remove(path: String) -> void:
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _unconfirmed_path(user_id: String) -> String:
	return _path_for(user_id).get_basename() + ".unconfirmed"

func _owned_path(user_id: String) -> String:
	return _path_for(user_id).get_base_dir().path_join("owned_%s" % _path_for(user_id).get_file().trim_prefix("outfit_"))

func _path_for(user_id: String) -> String:
	var safe := user_id.replace("/", "_").replace("\\", "_").replace(":", "_")
	return base_dir.path_join("outfit_%s.json" % safe)
