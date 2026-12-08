extends Node
signal outfit_saved(config: AvatarConfig)
## Autoload 名: Avatar —— avatar 模块唯一门面。
## 二期原生嵌入时，消息桥只与本类交互。

const MANIFEST_PATH := "res://assets/avatar/parts_manifest.json"
const BASE_RIG_SCENE := "res://assets/avatar/base/base_rig.tscn"
## demo 部件剔除名单。独立文件而非 manifest 字段——manifest 是管线产物会被覆写。
const DENYLIST_PATH := "res://assets/avatar/demo_denylist.json"
## NPC-only parts (SGODOT-229): in the catalogue for the outpost NPCs, out of every player pool. Separate file for
## the same reason as the denylist.
const NPC_ONLY_PATH := "res://assets/avatar/npc_only.json"
## SEN-C-430: a tester's outfit of on-demand pack parts, which no player can pick yet (C-417#4): `slot=part,slot=part`,
## worn over the saved look by load_outfit (so also sent to the room: only a QA server with APPEARANCE_PACK_PARTS=1
## takes it). Never saved (save_outfit keeps the saved parts in its slots, SEN-C-453), never in the wardrobe's lists.
## As LoadTrace: set only in a preview or internal package built
## with `build_worker_apk.sh … --qa-outfit SPEC` (the release package refuses it at staging and readback), or in a debug
## build started with the user argument --qa-outfit=SPEC; never in the release package whatever else is set.
const QA_OUTFIT_SETTING := "sensen/debug/qa_outfit"
const QA_OUTFIT_ARG := "--qa-outfit="
## Set only in the release package (tools/android/dynamic_farm_export.py RELEASE_SETTINGS).
const RELEASE_SETTING := "sensen/network/fixed_server"

var slot_table: AvatarSlotTable = preload("res://modules/avatar/data/slot_table.tres")
var catalog: PartCatalog
var cache := PartCache.new()
var store := LocalOutfitStore.new()
var loader: PartLoader
## Whose saves are read and written: the signed-in account (use_account, which Net calls on every sign-in, restore and
## sign-out: SEN-C-562), else SIGNED_OUT ("local"; also the one id before saves were kept per account).
var user_id := "local"
const SIGNED_OUT := "local"
## slot -> pack part id: the QA outfit (QA_OUTFIT_SETTING), empty unless a QA package or debug run sets one.
var qa_outfit: Dictionary = {}
## SEN-C-508: the on-demand pack parts the player owns, as the server last said (GET /v1/parcels/mine/wardrobe, a buy):
## id -> true. Kept on this phone (LocalOutfitStore.save_owned) so a saved look with a bought part keeps it on the next
## start, before the dressing room asks the server again. The builtin parts are owned by everyone and not listed.
var owned_parts: Dictionary = {}
## Whose owned_parts these are (user_id when read or set; a test or an account switch changes user_id).
var _owned_user := ""
var _owned_read := false
## SEN-C-552: true while outfit_saved tells of a look taken from the server (take_server_outfit), not one the player saved.
var restoring := false
## The parts warm_saved_outfit last asked for.
var _warming: Array[String] = []
## The rig scene (its skeleton and animations), read once in _ready and kept for every rig (C-371).
var _rig_scene: PackedScene
## SEN-C-453: the player's own on-demand parts (own_waiting_parts) whose pack failed to download are asked for again
## every retry_s while any still waits, as OnlineCrowd does for another player's: the rigs wearing the slot's default
## part meanwhile (Q-686) put the part on by themselves once the network is back, the player staying in the scene. The
## rigs share the loader, so one fetch serves every rig waiting for the pack, and a retry says nothing of its own.
const RETRY_S := 30.0
var retry_s := RETRY_S
var _retry_armed := false

func _ready() -> void:
	_read_rig()
	catalog = PartCatalog.load_from_file(MANIFEST_PATH)
	if catalog == null:
		push_error("AvatarService: manifest 加载失败，先运行转换管线")
		catalog = PartCatalog.new()
	var denylist := PartCatalog.load_denylist(DENYLIST_PATH)
	var denied := catalog.apply_denylist(denylist)
	if denied > 0:
		print("AvatarService: demo denylist 剔除 %d 个部件" % denied)
	var npc_only := PartCatalog.load_npc_only(NPC_ONLY_PATH)
	var npc := catalog.apply_npc_only(npc_only)
	if npc > 0:
		print("AvatarService: %d NPC-only parts kept out of the player pools" % npc)
	# Every pack's parts, from the base game's index (SEN-C-427): the packs themselves arrive as downloads. Both lists
	# hold for them too (SEN-C-430#6).
	if catalog.add_pack(PartCatalog.PACK_PARTS, denylist + npc_only) < 0:
		push_warning("AvatarService: 资源包部件清单加载失败 %s" % PartCatalog.PACK_PARTS)
	loader = PartLoader.new()
	loader.name = "PartLoader"
	loader.catalog = catalog
	loader.cache = cache
	add_child(loader)
	loader.pack_failed.connect(_on_pack_failed)
	qa_outfit = parse_qa_outfit(qa_outfit_spec(str(ProjectSettings.get_setting(QA_OUTFIT_SETTING, "")),
		bool(ProjectSettings.get_setting(RELEASE_SETTING, false)), OS.is_debug_build(), OS.get_cmdline_user_args()))
	if not qa_outfit.is_empty():
		print("AVATAR_QA_OUTFIT ", JSON.stringify(qa_outfit))

## The QA outfit's spec: never in the release package; else the package's setting, or a debug build's user argument.
static func qa_outfit_spec(setting: String, release: bool, debug_build: bool, user_args: PackedStringArray) -> String:
	if release: return ""
	if setting != "": return setting
	if debug_build:
		for a in user_args:
			if a.begins_with(QA_OUTFIT_ARG): return a.substr(QA_OUTFIT_ARG.length())
	return ""

## slot -> part for each `slot=part` of the spec naming an on-demand pack part in its own slot; anything else is left
## out (a builtin part, a part of another slot, an unknown id or slot).
func parse_qa_outfit(spec: String) -> Dictionary:
	var outfit := {}
	for item in spec.split(",", false):
		var pair := item.split("=")
		if pair.size() != 2: continue
		var slot := StringName(pair[0].strip_edges())
		var meta: PartCatalog.AvatarPartMeta = catalog.part(pair[1].strip_edges())
		if slot_table.slot(slot) != null and meta != null and meta.unreleased and meta.slot == slot:
			outfit[slot] = meta.id
	return outfit

func create_rig() -> AvatarRig:
	var packed := _rig_scene if _rig_scene != null else load(BASE_RIG_SCENE) as PackedScene
	var rig := packed.instantiate() as AvatarRig
	rig.setup(loader)
	rig.add_child(RigActivity.new())
	BlobShadow.attach(rig)
	return rig

func load_outfit() -> AvatarConfig:
	var cfg := _saved_outfit()
	for slot in qa_outfit: cfg.slots[slot] = qa_outfit[slot]
	return cfg

## The saved look (the default one before any save), without parts no longer here.
func _saved_outfit() -> AvatarConfig:
	var cfg := store.load_outfit(user_id)
	if cfg == null:
		cfg = slot_table.default_config()
	_drop_missing_parts(cfg)
	return cfg

## 把存档里已经不存在的部件换掉：必选槽回落到默认件，可选槽清空。
##
## 部件池会随版本增删（下架特殊材质件、denylist 剔除、改名），而存档是上个版本写的。
## 不清洗的话这些 id 会原样送进 rig，装配失败后弹一条 "Couldn't load ... Previous look
## kept."——2026-09-02 真机上就是这样：旧存档写着 cloth87/hairhat101，一进换装房就报错。
##
## 注意 catalog 此时已经过 denylist 过滤，所以被剔除的部件同样会在这里被换掉——
## 这是想要的：剔除名单上的东西不该还穿在身上。NPC-only parts (SGODOT-229) and unreleased pack parts
## (SEN-C-429) are swapped out the same way.
func _drop_missing_parts(cfg: AvatarConfig) -> void:
	for slot_def in slot_table.slots:
		var id := String(cfg.slots.get(slot_def.slot_name, ""))
		if id.is_empty() or (catalog.has_part(id) and not catalog.is_npc_only(id) and (not catalog.is_unreleased(id)
				or owns_part(id))):
			continue
		var replacement := slot_def.default_part if slot_def.required else ""
		cfg.slots[slot_def.slot_name] = replacement
		push_warning("AvatarService: 存档里的 %s 已不存在，%s 回落为 '%s'"
			% [id, slot_def.slot_name, replacement])

## SEN-C-508: whether the player owns the part: every builtin part a player may wear, and the pack parts bought with
## coins (owned_parts, as the server last said). Unknown, NPC-only: no.
func owns_part(id: String) -> bool:
	var meta: PartCatalog.AvatarPartMeta = catalog.part(id) if catalog != null else null
	if meta == null or meta.npc_only: return false
	if not meta.unreleased: return true
	if not _owned_read or _owned_user != user_id:
		_owned_read = true
		_owned_user = user_id
		owned_parts.clear()
		for part in store.load_owned(user_id): owned_parts[part] = true
	return owned_parts.has(id)

## SEN-C-508: the pack parts the server says the player owns now (a fetch or a buy): kept here and on this phone.
## `for_user`: whose answer it is (SEN-C-574: is_current_user).
func set_owned_parts(ids: Array, for_user := "") -> void:
	if not is_current_user(for_user): return
	_owned_read = true
	_owned_user = user_id
	owned_parts.clear()
	for id in ids:
		var meta: PartCatalog.AvatarPartMeta = catalog.part(str(id)) if catalog != null else null
		if meta != null and meta.unreleased: owned_parts[meta.id] = true
	var list: Array = owned_parts.keys()
	list.sort()
	store.save_owned(user_id, list)

func save_outfit(config: AvatarConfig) -> Error:
	var error := store.save_outfit(user_id, _without_qa_outfit(config))
	if error == OK: outfit_saved.emit(config.duplicate_config())
	return error

## SEN-C-562: the saves (look, owned parts, photo) are the signed-in account's: another account signed in on this phone
## neither wears nor saves the previous one's look, and starts from its own, else from its server's (take_server_farm),
## else from the default look. Everything wearing the saved look is told (outfit_saved, as for a look taken from the
## server: `restoring`). A look saved before the saves were per account (under SIGNED_OUT) goes to the first account
## signed in, unconfirmed (LocalOutfitStore.hand_over): that account's server look replaces it when it comes. Only the
## first account signed in after the update gets it (SEN-C-574: LocalOutfitStore.hand_over_once); a look saved later
## while signed out stays the signed-out one's. `account_id` "" (signed out): SIGNED_OUT.
func use_account(account_id: String) -> void:
	var next := account_id if not account_id.is_empty() else SIGNED_OUT
	if next != SIGNED_OUT: store.hand_over_once(SIGNED_OUT, next)
	if next == user_id: return
	user_id = next
	restoring = true
	outfit_saved.emit(load_outfit())
	restoring = false

## Whether this account's look was saved here by the player or taken from its server (not the default look, nor an
## unconfirmed one: LocalOutfitStore.is_unconfirmed).
func has_own_outfit() -> bool:
	return store.has_outfit(user_id) and not store.is_unconfirmed(user_id)

## SEN-C-574: whether a server's answer asked for `for_user` (user_id when the request went out) is still for the
## account whose saves are used: an answer for the account signed in before a switch is dropped, never written into the
## next one's saves. "" : no request behind it (a test, a caller that asks nothing), taken as the current account's.
func is_current_user(for_user: String) -> bool:
	return for_user.is_empty() or for_user == user_id

## SEN-C-552: the look the server keeps for the account (the parcel farm's `outfit`, {version: 1, slots}), taken when
## this phone has no look of its own saved (a new install, another phone, its data cleared): saved here as Done would
## save it, so everything following the saved look (outfit_saved) wears it, and the dressing room starts from it, not
## from the default look. A look saved on this phone stays as it is (an unconfirmed one does not: SEN-C-562). Whether it
## was taken. `for_user`: whose answer it is (SEN-C-574: is_current_user).
func take_server_outfit(raw: Variant, for_user := "") -> bool:
	if not is_current_user(for_user) or has_own_outfit() or not raw is Dictionary or raw.get("version") != 1 or not raw.get("slots") is Dictionary:
		return false
	var cfg := slot_table.default_config()
	for slot in slot_table.slot_names():
		var id = raw.slots.get(String(slot))
		if id is String: cfg.slots[slot] = id
	if store.save_outfit(user_id, cfg) != OK: return false
	restoring = true
	outfit_saved.emit(load_outfit())
	restoring = false
	return true

## SEN-C-552: the parcel farm as the server sent it (GET /parcels/mine, an entry, a command's answer), for a phone with
## no look saved: the pack parts it says the player bought (so the look keeps them), then its outfit
## (take_server_outfit). With a look saved here, or a farm without an outfit, nothing changes; nor with an answer asked
## for another account than the one signed in now (`for_user`, SEN-C-574: is_current_user).
func take_server_farm(farm: Variant, for_user := "") -> bool:
	if not is_current_user(for_user) or has_own_outfit() or not farm is Dictionary or not farm.get("outfit") is Dictionary:
		return false
	if farm.get("parts_bought") is Dictionary: set_owned_parts(farm.parts_bought.keys(), for_user)
	return take_server_outfit(farm.get("outfit"), for_user)

## What save_outfit writes: `config` with each QA outfit slot as the save has it, whatever is worn there (the QA part,
## or the stand-in while its pack downloads). load_outfit wears the QA outfit in those slots again anyway.
func _without_qa_outfit(config: AvatarConfig) -> AvatarConfig:
	if qa_outfit.is_empty(): return config
	var saved := _saved_outfit()
	var cfg := config.duplicate_config()
	for slot in qa_outfit:
		if saved.slots.has(slot): cfg.slots[slot] = saved.slots[slot]
		else: cfg.slots.erase(slot)
	return cfg

## The player's own on-demand parts not here yet: those of load_outfit's look (the saved look, the QA outfit) whose
## pack is not mounted.
func own_waiting_parts() -> Array[String]:
	var waiting: Array[String] = []
	if loader == null: return waiting
	var cfg := load_outfit()
	for slot in slot_table.slot_names():
		var id := String(cfg.slots.get(slot, ""))
		if id != "" and not waiting.has(id) and not loader.is_available(id): waiting.append(id)
	return waiting

## A pack the player's own look waits for could not be mounted: ask again in retry_s, once however many rigs heard it.
## Not for a pack that needs the player's yes first (over the ask size, Q-686) nor without the pack service.
func _on_pack_failed(pack: String, code: String) -> void:
	if _retry_armed or code in ["NEEDS_CONFIRMATION", "DISABLED"] or not is_inside_tree(): return
	if not own_waiting_parts().any(func(id: String): return catalog.part(id).pack == pack): return
	_retry_armed = true
	get_tree().create_timer(retry_s).timeout.connect(_retry_own)

## Ask again for the packs the player's own look still waits for, and again every retry_s while any part waits (a pack
## mounted without the part is asked for only once the manifest changes: PartLoader).
func _retry_own() -> void:
	var waiting := own_waiting_parts()
	_retry_armed = not waiting.is_empty() and is_inside_tree()
	if not _retry_armed: return
	get_tree().create_timer(retry_s).timeout.connect(_retry_own)
	for id in waiting: loader.fetch(id)

## Starts loading the saved outfit's parts into the cache on the loader's threads, so the first rig to wear it later
## shows at once instead of waiting for a cold load (C-133: the dynamic farm map has no player of its own, so after a
## cold start its profile's figure waited ~3 s). Nothing is applied or saved; a part already cached is not asked for
## again, and one still loading is joined, not loaded twice (PartLoader). Not under Compatibility
## (AppRouter.sync_loads), where the loader would load on the main thread. The parts asked for, by id.
func warm_saved_outfit() -> Array[String]:
	var asked: Array[String] = []
	var router := get_node_or_null("/root/AppRouter")
	if loader == null or (router != null and router.sync_loads): return asked
	var cfg := load_outfit()
	for slot in slot_table.slot_names():
		var id := String(cfg.slots.get(slot, ""))
		if id.is_empty() or asked.has(id) or cache.get_part(id) != null: continue
		loader.request_part(id)
		asked.append(id)
	_warming = asked
	if not asked.is_empty() and is_inside_tree(): _log_warmed(asked)
	return asked

## The QA log says when the warmed parts have loaded: `AVATAR_OUTFIT_WARM {"parts":…,"ms":…}`. Here, not in the
## caller: this service stays while a scene that asked may go.
func _log_warmed(asked: Array[String]) -> void:
	var start := Time.get_ticks_msec()
	while is_same(_warming, asked) and warming(): await get_tree().process_frame
	if is_same(_warming, asked): print("AVATAR_OUTFIT_WARM ", JSON.stringify({"parts": asked.size(), "ms": Time.get_ticks_msec() - start}))

## Whether a part warm_saved_outfit asked for is still loading (once each is cached or has failed, false).
func warming() -> bool:
	return loader != null and _warming.any(func(id: String): return loader.loading(id))

## C-371: reads the base rig once, here at start behind the boot splash, so no scene reads it while it loads (on a cold
## start about 0.15 s of a tablet's main thread, C-289). It replaces C-289's warm_rig, a read on the loader's threads:
## a create_rig while that read was under way waited for it on the main thread, and under Compatibility, with the
## loader's threads busy with work waiting for the main thread, never went on. The QA log says what it cost:
## `AVATAR_RIG_READ {"ms":…}`.
func _read_rig() -> void:
	var start := Time.get_ticks_usec()
	_rig_scene = load(BASE_RIG_SCENE) as PackedScene
	print("AVATAR_RIG_READ ", JSON.stringify({"ms": snappedf((Time.get_ticks_usec() - start) / 1000.0, 0.1)}))

## Local player rigs follow committed outfits; editor drafts and remote rigs do not.
func follow_saved_outfit(rig: AvatarRig) -> void:
	rig.apply_config(load_outfit())
	outfit_saved.connect(rig.apply_config)
