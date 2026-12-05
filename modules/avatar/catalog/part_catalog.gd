class_name PartCatalog
extends RefCounted

const MANIFEST_VERSION := 1
const REQUIRED_FIELDS := ["id", "slot", "attach", "res"]
const DENYLIST_VERSION := 1
const NPC_ONLY_VERSION := 1
const PACKS_DIR := "res://assets/avatar/packs"
## pack_index() as shipped in the base game (SEN-C-427).
const PACK_PARTS := "res://assets/avatar/pack_parts.json"

class AvatarPartMeta:
	extends RefCounted
	var id: String
	var slot: StringName
	var attach: String
	var tier: int = 0
	var pack: String = "builtin"
	var res_path: String
	var thumb_path: String = ""
	var offset_pos := Vector3.ZERO
	var offset_rot_deg := Vector3.ZERO
	var offset_scale := Vector3.ONE
	## Made for an NPC (SGODOT-229): part(id) finds it, the player and passer-by pools (parts_for_slot) do not.
	var npc_only := false
	## From an on-demand pack and not released to players (SEN-C-429): part(id) finds it, no pool does.
	var unreleased := false
	var order := 0   # position in the manifest: a part moved back into a pool goes back to its place

var _by_id: Dictionary = {}
var _by_slot: Dictionary = {}
var _npc_by_slot: Dictionary = {}   # slot → NPC-only metas, kept out of _by_slot

static func load_from_file(path: String) -> PartCatalog:
	var data = _read_manifest(path)
	if data == null:
		return null
	var cat := PartCatalog.new()
	for entry in data.parts:
		var meta := _meta(entry, cat._by_id.size())
		if meta == null:
			return null
		if cat._by_id.has(meta.id):
			push_warning("PartCatalog: 重复 id %s" % meta.id)
			return null
		cat._by_id[meta.id] = meta
		if not cat._by_slot.has(meta.slot):
			cat._by_slot[meta.slot] = []
		cat._by_slot[meta.slot].append(meta)
	return cat

## Adds one on-demand pack's parts (PACKS_DIR/<pack>/parts_manifest.json, SEN-C-429) as unreleased: part(id) finds
## them, every player pool leaves them out — which ones open to players and how waits for the owner (C-417#4).
## All or nothing: -1 when the file is missing or malformed or an id is taken, else how many parts it added.
## `left_out`: ids the demo denylist or the NPC-only list name, not added at all (SEN-C-430#6: no wire look carries
## them, as the server's AppearanceCatalog refuses them).
func add_pack(path: String, left_out := PackedStringArray()) -> int:
	var data = _read_manifest(path)
	if data == null:
		return -1
	var metas: Array = []
	var seen := {}
	for entry in data.parts:
		var meta := _meta(entry, _by_id.size() + metas.size())
		if meta == null or meta.pack == "builtin" or _by_id.has(meta.id) or seen.has(meta.id):
			push_warning("PartCatalog: 资源包清单里的条目非法或 id 重复 %s: %s" % [path, str(entry)])
			return -1
		seen[meta.id] = true
		if meta.id in left_out: continue
		meta.unreleased = true
		metas.append(meta)
	for meta in metas:
		_by_id[meta.id] = meta
	return metas.size()

## Every pack's part entries in one file (SEN-C-427), PACK_PARTS in the base game: the packs themselves stay out of
## every package, so this is how the game knows a part another player wears, its slot and the pack to download.
## The entries as the pack manifests write them (unity_guid left out), packs in name order. extract_parts.gd writes
## it after a conversion; test_pack_parts keeps it equal to the pack manifests.
static func pack_index(dir := PACKS_DIR) -> Dictionary:
	var parts: Array = []
	for path in pack_manifests(dir):
		var data = _read_manifest(path)
		if data == null: continue
		for entry in data.parts:
			var kept: Dictionary = (entry as Dictionary).duplicate()
			kept.erase("unity_guid")
			parts.append(kept)
	return {"version": MANIFEST_VERSION, "parts": parts}

## The pack manifests under dir, in name order. None in an exported package: every export leaves the packs out
## (tools/android/dynamic_farm_export.py ON_DEMAND); they arrive as downloadable resource packs.
static func pack_manifests(dir := PACKS_DIR) -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(dir): return out
	var packs := DirAccess.get_directories_at(dir)
	packs.sort()
	for pack in packs:
		var path := "%s/%s/parts_manifest.json" % [dir, pack]
		if FileAccess.file_exists(path): out.append(path)
	return out

func is_unreleased(id: String) -> bool:
	var meta: AvatarPartMeta = _by_id.get(id)
	return meta != null and meta.unreleased

static func _read_manifest(path: String):
	if not FileAccess.file_exists(path):
		push_warning("PartCatalog: manifest 不存在 %s" % path)
		return null
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != MANIFEST_VERSION:
		push_warning("PartCatalog: manifest 版本/格式非法 %s" % path)
		return null
	if typeof(data.get("parts")) != TYPE_ARRAY:
		return null
	return data

static func _meta(entry, order: int) -> AvatarPartMeta:
	if typeof(entry) != TYPE_DICTIONARY:
		return null
	for field in REQUIRED_FIELDS:
		if not entry.has(field):
			push_warning("PartCatalog: 缺字段 %s: %s" % [field, str(entry)])
			return null
	var meta := AvatarPartMeta.new()
	meta.order = order
	meta.id = entry.id
	meta.slot = StringName(entry.slot)
	meta.attach = entry.attach
	meta.tier = int(entry.get("tier", 0))
	meta.pack = str(entry.get("pack", "builtin"))
	meta.res_path = entry.res
	meta.thumb_path = str(entry.get("thumb", ""))
	var off = entry.get("offset")
	if typeof(off) == TYPE_DICTIONARY:
		meta.offset_pos = _vec3(off.get("pos"), Vector3.ZERO)
		meta.offset_rot_deg = _vec3(off.get("rot"), Vector3.ZERO)
		meta.offset_scale = _vec3(off.get("scale"), Vector3.ONE)
	if meta.attach != "mesh" and meta.attach != "socket":
		return null
	return meta

static func _vec3(v, fallback: Vector3) -> Vector3:
	if typeof(v) == TYPE_ARRAY and v.size() == 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback

func part(id: String) -> AvatarPartMeta:
	return _by_id.get(id)

func has_part(id: String) -> bool:
	return _by_id.has(id)

## The parts a player may wear in this slot (outfit list, random passers-by). include_npc adds the NPC-only parts
## (tools, contact sheets); that list is a new array, the default one is the catalogue's own (see apply_denylist).
func parts_for_slot(slot: StringName, include_npc := false) -> Array:
	if not include_npc: return _by_slot.get(slot, [])
	return _by_slot.get(slot, []) + _npc_by_slot.get(slot, [])

func is_npc_only(id: String) -> bool:
	var meta: AvatarPartMeta = _by_id.get(id)
	return meta != null and meta.npc_only

## Marks parts as NPC-only (SGODOT-229): they leave parts_for_slot() but stay findable by part(id), so the outpost
## NPCs can wear them while no player outfit, passer-by or online appearance can. Unknown ids are ignored; an
## empty list changes nothing. Returns how many parts it marked.
func apply_npc_only(ids: PackedStringArray) -> int:
	var marked := 0
	for id in ids:
		if set_npc_only(id, true): marked += 1
	return marked

## One part in or out of the NPC-only set; false when the id is unknown or already so.
func set_npc_only(id: String, on: bool) -> bool:
	var meta: AvatarPartMeta = _by_id.get(id)
	if meta == null or meta.npc_only == on or meta.unreleased: return false
	meta.npc_only = on
	var pool: Array = _by_slot.get(meta.slot, [])
	if not _by_slot.has(meta.slot): _by_slot[meta.slot] = pool
	var npc: Array = _npc_by_slot.get(meta.slot, [])
	if not _npc_by_slot.has(meta.slot): _npc_by_slot[meta.slot] = npc
	if on:
		pool.erase(meta)   # in place: callers holding the pool see it shrink, as with apply_denylist
		npc.append(meta)
	else:
		npc.erase(meta)
		pool.append(meta)
		pool.sort_custom(func(a, b): return a.order < b.order)   # in place, manifest order
	return true

func size() -> int:
	return _by_id.size()

func all_ids() -> Array:
	return _by_id.keys()

## 从可选集合里剔除若干部件（付费高级部件在统一 toon shader 下呈平面色，
## 本周不做专用 shader，先不让它们出现在换装列表和随机路人池里）。
## 返回实际剔除数量；名单里不存在的 id 静默忽略。
func apply_denylist(ids: PackedStringArray) -> int:
	var removed := 0
	for id in ids:
		var meta: AvatarPartMeta = _by_id.get(id)
		if meta == null:
			continue
		_by_id.erase(id)
		# arr 是 _by_slot 里存的那个 Array 对象本身（Godot Array 是引用类型），
		# 不是拷贝——parts_for_slot() 返回的也是同一个对象，所以这里的 erase
		# 就是在改调用方手里那份池子。是有意为之：谁给这行加 .duplicate() 防御性
		# 拷贝，剔除名单会静默失效，而且测试照样全绿（没有用例断言对象同一性）。
		var arr: Array = _by_slot.get(meta.slot, [])
		arr.erase(meta)
		(_npc_by_slot.get(meta.slot, []) as Array).erase(meta)
		removed += 1
	return removed

## The NPC-only list (assets/avatar/npc_only.json: {"version": 1, "npc_only": [ids]}). Like the denylist it lives
## outside parts_manifest.json, which extract_parts.gd rewrites on every conversion. Missing or malformed = empty.
static func load_npc_only(path: String) -> PackedStringArray:
	return _load_ids(path, NPC_ONLY_VERSION, "npc_only")

static func _load_ids(path: String, version: int, key: String) -> PackedStringArray:
	if not FileAccess.file_exists(path):
		return PackedStringArray()
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != version or typeof(data.get(key)) != TYPE_ARRAY:
		push_warning("PartCatalog: %s 版本/格式非法 %s" % [key, path])
		return PackedStringArray()
	var out := PackedStringArray()
	for x in data.get(key):
		out.append(str(x))
	return out

## 读 demo 剔除名单。**独立于 parts_manifest.json**——后者是管线产物，
## extract_parts.gd 每次转换全量覆写，写进去的标记必被擦除。
## 文件缺失或格式非法都返回空数组（不剔除），不阻断启动。
static func load_denylist(path: String) -> PackedStringArray:
	if not FileAccess.file_exists(path):
		return PackedStringArray()
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("version", 0)) != DENYLIST_VERSION:
		push_warning("PartCatalog: denylist 版本/格式非法 %s" % path)
		return PackedStringArray()
	var raw = data.get("hidden")
	if typeof(raw) != TYPE_ARRAY:
		push_warning("PartCatalog: denylist 缺 hidden 数组 %s" % path)
		return PackedStringArray()
	var out := PackedStringArray()
	for x in raw:
		out.append(str(x))
	return out
