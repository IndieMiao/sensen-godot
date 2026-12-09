class_name AvatarRig
extends Node3D

const PoseFade = preload("res://modules/avatar/assembly/pose_fade.gd")
const BoneHold = preload("res://modules/avatar/assembly/bone_hold.gd")

signal config_applied(config: AvatarConfig)
signal slot_applied(slot: StringName, part_id: String)
signal part_load_failed(slot: StringName, part_id: String, err: int)
signal busy_changed(busy: bool)
## SEN-C-427: an on-demand part's pack could not be downloaded (Packs' code); its slot keeps the stand-in.
signal part_download_failed(slot: StringName, part_id: String, code: String)

@export var slot_table: AvatarSlotTable
var skeleton: Skeleton3D
var assembler: AvatarAssembler = AvatarAssemblerMerged.new()
var loader: PartLoader

var _current: Dictionary = {}      # slot -> part_id（已应用）
var _desired: Dictionary = {}      # slot -> part_id（目标）
var _slot_request: Dictionary = {} # slot -> request_id（in-flight）
var _req_slot: Dictionary = {}     # request_id -> slot
var _loaded_defs: Dictionary = {}  # slot -> AvatarPartDef（当前已装）
var _pending_defs: Dictionary = {} # slot -> AvatarPartDef|null（到货待应用）
## SEN-C-427 (Q-686): slot -> an on-demand part whose pack is not mounted yet. The slot's default part stands in (an
## optional slot stays empty) until the pack is mounted, then the part itself goes on.
var _waiting: Dictionary = {}
var _upgrades: Dictionary = {}     # slot -> part id: the request putting a waited-for part on (the rig is not busy for it)
var _initial_loading := false
var _last_busy := false

func _ready() -> void:
	if skeleton == null:
		skeleton = _find_skeleton(self)

## `blend` (s, SEN-C-606): what is drawn eases from the pose drawn now to the new clip over that time (PoseFade) instead
## of jumping to its first frame; 0 cuts as before.
func play_motion(id: String, blend := 0.0) -> void:
	var player := get_node_or_null("AnimationPlayer") as AnimationPlayer
	if player == null or not player.has_animation(id): return
	if player.current_animation == id and player.is_playing(): return
	if blend > 0.0: _fade(blend)
	# Locomotion clips omit tracks written by full-body labour clips.
	player.stop()
	if skeleton: skeleton.reset_bone_poses()
	player.play(id)
	player.advance(0)

## SEN-C-606: holds the named bones in these local rotations over any clip ({} lets go), easing in or out over `blend` s.
func hold_bones(rotations: Dictionary, blend := 0.0) -> void:
	if skeleton == null: return
	var hold := skeleton.get_node_or_null("BoneHold") as BoneHold
	if hold == null:
		if rotations.is_empty(): return
		hold = BoneHold.new()
		hold.name = "BoneHold"
		skeleton.add_child(hold)
		var fade := skeleton.get_node_or_null("PoseFade")
		if fade != null: skeleton.move_child(hold, fade.get_index())   # held first, the fade over it
	if rotations.is_empty() and not hold.holding(): return
	if blend > 0.0: _fade(blend)
	hold.hold(rotations)

func _fade(seconds: float) -> void:
	if skeleton == null: return
	var fade := skeleton.get_node_or_null("PoseFade") as PoseFade
	if fade == null:
		fade = PoseFade.new()
		fade.name = "PoseFade"
		skeleton.add_child(fade)
	fade.fade(seconds)

func setup(p_loader: PartLoader) -> void:
	loader = p_loader
	loader.load_finished.connect(_on_load_finished)
	loader.load_failed.connect(_on_load_failed)
	loader.pack_ready.connect(_on_pack_ready)
	loader.pack_failed.connect(_on_pack_failed)

func apply_config(config: AvatarConfig) -> void:
	if _current.is_empty():
		_initial_loading = true
		visible = false
	for slot in slot_table.slot_names():
		_set_desired(slot, String(config.slots.get(slot, "")))
	_try_apply()
	_sync_busy_state()

func equip(slot: StringName, part_id: String) -> void:
	_set_desired(slot, part_id)
	_try_apply()
	_sync_busy_state()

func unequip(slot: StringName) -> void:
	var sdef := slot_table.slot(slot)
	if sdef and sdef.required:
		equip(slot, sdef.default_part)
	else:
		equip(slot, "")

func current_config() -> AvatarConfig:
	var cfg := AvatarConfig.new()
	for slot in slot_table.slot_names():
		cfg.slots[slot] = String(_current.get(slot, ""))
	return cfg

## 装配状态以目标请求为准。保存方必须等它变为 false，才能持久化 current_config()。
## A slot waiting for its pack (SEN-C-427) wears its stand-in meanwhile and does not keep the rig busy, nor does putting
## the part on once the pack is mounted: the figure stays on show throughout.
func is_busy() -> bool:
	if _initial_loading or not _pending_defs.is_empty(): return true
	return _slot_request.keys().any(func(slot): return not _upgrades.has(slot))

## The on-demand parts still waiting for their packs, slot -> part id (SEN-C-427).
func waiting_parts() -> Dictionary:
	return _waiting.duplicate()

## Ask again for the packs the waiting slots need (one that failed, say the network was down); a pack being fetched
## is not asked for twice.
func retry_downloads() -> void:
	for slot in _waiting.keys():
		loader.fetch(_waiting[slot])

## The part drawn in `slot` (applied, not just asked for), null for none. SEN-C-634: the dressing room frames an outfit
## tried on under the buy bar down to its hem.
func worn_part(slot: StringName) -> AvatarPartDef:
	return _loaded_defs.get(slot)

func is_slot_busy(slot: StringName) -> bool:
	return _slot_request.has(slot) or _pending_defs.has(slot)

## UI 用目标态即时标记用户刚点的选项，不必等异步资源到货后才改变选中态。
func desired_part(slot: StringName) -> String:
	return String(_desired.get(slot, _current.get(slot, "")))

func desired_config() -> AvatarConfig:
	var cfg := AvatarConfig.new()
	for slot in slot_table.slot_names():
		cfg.slots[slot] = desired_part(slot)
	return cfg

func _set_desired(slot: StringName, part_id: String) -> void:
	_desired[slot] = part_id
	if part_id != "" and _upgrades.get(slot, "") == part_id: return   # already being put on: the figure stays shown
	_waiting.erase(slot)
	if part_id != "" and String(_current.get(slot, "")) != part_id and not loader.is_available(part_id):
		# Q-686: the slot's default part until the part's pack is mounted, no block or placeholder (LOCK-24).
		_waiting[slot] = part_id
		_wear(slot, _stand_in(slot))
		loader.fetch(part_id)
		return
	_wear(slot, part_id)

## Put `part_id` on the slot ("" empties it), loading it first unless it is on already.
func _wear(slot: StringName, part_id: String) -> void:
	_cancel_request(slot)
	if part_id == "":
		if _current.get(slot, "") != "" or _pending_defs.has(slot):
			_pending_defs[slot] = null
		return
	if String(_current.get(slot, "")) == part_id:
		_pending_defs.erase(slot)
		return
	var rid := loader.request_part(part_id)
	_slot_request[slot] = rid
	_req_slot[rid] = slot

func _cancel_request(slot: StringName) -> void:
	_upgrades.erase(slot)
	if not _slot_request.has(slot): return
	var old_req: int = _slot_request[slot]
	loader.cancel(old_req)
	_req_slot.erase(old_req)
	_slot_request.erase(slot)

## What a slot wears while its part's pack downloads: the slot's default part, or nothing for an optional slot (its
## default is empty, as a new player's).
func _stand_in(slot: StringName) -> String:
	var sdef := slot_table.slot(slot)
	return sdef.default_part if sdef and sdef.required else ""

## The waiting parts of `pack` whose files are here now go on; any other keeps waiting.
func _on_pack_ready(pack: String) -> void:
	var any := false
	for slot in _waiting.keys():
		var meta = loader.catalog.part(_waiting[slot]) if loader.catalog else null
		if meta == null or meta.pack != pack or not loader.is_available(_waiting[slot]): continue
		var id: String = _waiting[slot]
		_waiting.erase(slot)
		_wear(slot, id)
		if _slot_request.has(slot): _upgrades[slot] = id
		any = true
	if any:
		_try_apply()
		_sync_busy_state()

## A part whose file is here after all (the pack mounted, another of its parts missing) goes on; the rest wait.
func _on_pack_failed(pack: String, code: String) -> void:
	_on_pack_ready(pack)
	for slot in _waiting.keys():
		var meta = loader.catalog.part(_waiting[slot]) if loader.catalog else null
		if meta != null and meta.pack == pack: part_download_failed.emit(slot, _waiting[slot], code)

func _on_load_finished(request_id: int, part_id: String, resource: Resource) -> void:
	var slot = _req_slot.get(request_id)
	if slot == null:
		return
	_req_slot.erase(request_id)
	_slot_request.erase(slot)
	_upgrades.erase(slot)
	var def := resource as AvatarPartDef
	if def == null:
		_handle_slot_failure(slot, part_id, ERR_INVALID_DATA)
		_sync_busy_state()
		return
	_pending_defs[slot] = def
	_try_apply()
	_sync_busy_state()

func _on_load_failed(request_id: int, part_id: String, err: int) -> void:
	var slot = _req_slot.get(request_id)
	if slot == null:
		return
	_req_slot.erase(request_id)
	_slot_request.erase(slot)
	_upgrades.erase(slot)
	_handle_slot_failure(slot, part_id, err)
	_sync_busy_state()

func _handle_slot_failure(slot: StringName, part_id: String, err: int) -> void:
	part_load_failed.emit(slot, part_id, err)
	if _waiting.has(slot):   # the stand-in failed: the slot keeps what it wears and still waits for its pack
		_try_apply()
		return
	var sdef := slot_table.slot(slot)
	if sdef and sdef.required and part_id != sdef.default_part and sdef.default_part != "" \
			and String(_current.get(slot, "")) != sdef.default_part:
		var rid := loader.request_part(sdef.default_part)
		_desired[slot] = sdef.default_part
		_slot_request[slot] = rid
		_req_slot[rid] = slot
		return
	_desired[slot] = String(_current.get(slot, ""))
	_try_apply()

func _try_apply() -> void:
	if _initial_loading and not _slot_request.is_empty():
		return
	if not _pending_defs.is_empty():
		var applied_slots := _pending_defs.keys()
		for slot in _pending_defs:
			var def = _pending_defs[slot]
			if def == null:
				_loaded_defs.erase(slot)
				_current[slot] = ""
			else:
				_loaded_defs[slot] = def
				_current[slot] = def.id
		_pending_defs.clear()
		assembler.rebuild(self, _loaded_defs)
		for slot in applied_slots:
			slot_applied.emit(slot, String(_current.get(slot, "")))
	if _initial_loading and _slot_request.is_empty():
		_initial_loading = false
		visible = true
		config_applied.emit(current_config())

func _sync_busy_state() -> void:
	var busy := is_busy()
	if busy == _last_busy:
		return
	_last_busy = busy
	busy_changed.emit(busy)

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null
