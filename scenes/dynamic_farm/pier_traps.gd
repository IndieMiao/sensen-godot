extends Control
## SEN-C-777 (R20, R37; C-748 final §8 “鱼笼最多 3 个，放码头，装 1 个鱼饵，8 小时收 3 条鱼”; LOCK-07 v2 and LOCK-11 reused): the
## fish traps made at the workbench sit at the pier, by the entrance on the deck. Once the bag holds one, a facility button shows
## there within about 8 m (P0's fish trap icon) and opens into the `Fish Traps` strip in reach, its fact the traps waiting or
## ready (`2 ready`, READY badge). A tap walks the player there and opens the traps' panel (traps_panel.gd). `spot` is set by
## the pier (its entrance + SPOT on the deck).
signal open_requested

const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const NEAR_M := 8.0
const OPEN_M := 2.0
## The traps' place: this far from the entrance along the deck (m), the button this high over it.
const SPOT := Vector3(2.0, 0.0, -3.0)
const BADGE_Y := 1.0
## SEN-C-852 (SEN-C-832#15, #17 as relayed on SEN-C-852#4): the traps' own model, MODEL (its pivot at deck level, its own
## size), under the `FishTrapMount` at the traps' spot (the walkable point by entrance + SPOT; Vector3(2, 0, 7.45) on the
## Aquatic Park pier), turned MODEL_TURN about +Y (−78°: the trap's mouth toward the player coming in); it stands while a
## trap is owned. Without that file the mount stays empty: the pier looks as before.
const MODEL := "res://assets/dynamic_farm/processing/fish_trap.tscn"
const MOUNT := "FishTrapMount"
const MODEL_TURN := -78.0 * PI / 180.0

var pier   # parcel_pier.gd
var spot := Vector3.ZERO
var icon: UiWorldIconButton
var bar: UiWorldNameBar
var _open := false
## SEN-C-852: the model's mount on the pier (mount()), null before it.
var mount_node: Node3D

func _init(pier_) -> void:
	pier = pier_
	name = "PierTraps"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon = UiWorldIconButton.new()
	icon.name = "Icon_traps"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.icon = P0Logic.icon("trap_fish")
	icon.visible = false
	add_child(icon)
	bar = UiWorldNameBar.new()
	bar.name = "Strip_traps"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.icon = icon.icon
	bar.text = Copy.TRAPS
	bar.visible = false
	add_child(bar)

## The traps owned (fish traps in the bag), 0 without the rules' traps.
static func owned(rules: Dictionary, farm: Dictionary) -> int:
	var t: Dictionary = rules.get("processing", {}).get("traps", {})
	return int(farm.get("bag", {}).get(t.get("item", ""), 0)) if not t.is_empty() else 0

## How many traps are ready to collect at `now`.
static func ready_count(rules: Dictionary, farm: Dictionary, now: int) -> int:
	var n := 0
	for i in owned(rules, farm):
		var slot := Processing.trap_slot(rules, farm, i)
		if not slot.is_empty() and now >= int(slot.ready_at): n += 1
	return n

## The mount's transform in the pier's frame: at `at` (the traps' spot) on the deck, MODEL_TURN.
static func placement(at: Vector3) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, MODEL_TURN), Vector3(at.x, 0.0, at.z))

## SEN-C-852: puts the traps' mount on `pier_node` (once) at `at` (the traps' spot) with MODEL in it where that file is in
## the build; hidden until a trap is owned (refresh).
func mount(pier_node: Node3D, at: Vector3) -> Node3D:
	if mount_node != null: return mount_node
	mount_node = Node3D.new()
	mount_node.name = MOUNT
	mount_node.transform = placement(at)
	mount_node.visible = false
	if ResourceLoader.exists(MODEL) and load(MODEL) is PackedScene:
		var trap = (load(MODEL) as PackedScene).instantiate()
		if trap is Node3D:
			trap.name = "FishTrap"
			mount_node.add_child(trap)
		elif trap != null: trap.free()
	pier_node.add_child(mount_node)
	return mount_node

## Each frame: where the button sits, whether it shows (`allowed` and a trap owned), whether it opens (the player in reach).
func refresh(player: Vector3, allowed: bool, rules: Dictionary, farm: Dictionary, now: int) -> void:
	if mount_node != null: mount_node.visible = owned(rules, farm) > 0
	if not allowed or owned(rules, farm) <= 0 or pier.cam == null:
		icon.visible = false
		bar.visible = false
		_open = false
		return
	var at: Vector3 = spot + Vector3(0.0, BADGE_Y, 0.0)
	var flat := Vector2(spot.x - player.x, spot.z - player.z).length()
	var screen: Vector2 = pier.cam.unproject_position(at)
	var on: bool = flat <= NEAR_M and not pier.cam.is_position_behind(at) and get_viewport_rect().has_point(screen)
	var ready := ready_count(rules, farm, now)
	icon.status = UiStatusBadge.State.READY if ready > 0 else -1
	bar.status = icon.status
	bar.fact = Copy.READY % ready if ready > 0 else ""
	icon.place_at(screen)
	var open: bool = on and flat <= OPEN_M
	if open:
		bar.anchor_at(screen)
		if not _open:
			bar.set_openness(0.0)
			bar.visible = true
			bar.expand()
		icon.visible = false
	else:
		bar.visible = false
		icon.visible = on
	_open = open

## A tap on the button or the strip: true when it was one of them (and the panel is asked for).
func tap(screen: Vector2) -> bool:
	var hit := (bar.visible and bar.hit_rect().has_point(screen)) or (icon.visible and icon.hit_rect().has_point(screen))
	if hit: open_requested.emit()
	return hit
