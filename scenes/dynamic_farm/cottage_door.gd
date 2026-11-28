extends Control
## The cottage's door on the farm (C-224; SEN-C-220 ③, owner SEN-Q-343): a facility as LOCK-07 v2 has them — within
## about 8 m the door shows its icon button (P0's home icon, as P0's farmhouse door); in reach it opens into the
## `Cottage` strip. The button, the strip or the door itself take the tap: the player walks to the door and goes in
## (dynamic_farm.gd open_cottage). Only the owner's own cottage has one; none while a mode holds the screen (the book,
## placing, arranging) or an overlay is up.
signal enter_requested

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const NEAR_M := 8.0
const OPEN_M := 2.6
## The door on the cottage model's front, in its own frame (tools/art/build_farm_assets.py door(): x −0.35, 0.45 wide,
## 0.84 high on the wall at z 0.795, the step to z 1.13); its button rides just over the door's top.
const DOOR_X := -0.35
const BADGE := Vector3(DOOR_X, 1.05, 0.95)
const DOOR_BOX := AABB(Vector3(DOOR_X - 0.26, 0.0, 0.7), Vector3(0.52, 0.95, 0.45))

var body   # dynamic_farm.gd
var icon: UiWorldIconButton
var bar: UiWorldNameBar
var _open := false

func _init(body_) -> void:
	body = body_
	name = "CottageDoor"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon = UiWorldIconButton.new()
	icon.name = "Icon_cottage"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.icon = load("res://assets/p0/icons/home.svg")
	icon.visible = false
	add_child(icon)
	bar = UiWorldNameBar.new()
	bar.name = "Strip_cottage"
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.icon = icon.icon
	bar.text = KitchenCopy.PLACE
	bar.visible = false
	add_child(bar)

## The cottage's node on the farm, or null.
func _home_node() -> Node3D:
	var farm: Dictionary = body.farm_state()
	var home := ParcelFarm.home_building(farm)
	return body.building_node(int(home.get("id", -1))) if not home.is_empty() else null

## Each frame: where the button sits, whether it shows, whether it opens (the player in reach).
func refresh(player: Vector3, allowed: bool) -> void:
	var node := _home_node()
	if node == null or not allowed:
		icon.visible = false
		bar.visible = false
		_open = false
		return
	var at: Vector3 = node.global_transform * BADGE
	var flat := Vector2(at.x - player.x, at.z - player.z).length()
	var screen: Vector2 = body.screen_point(at)
	var on := flat <= NEAR_M and get_viewport_rect().has_point(screen)
	var open := on and flat <= OPEN_M
	icon.place_at(screen)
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

## A tap on the button, the strip or the door: true when it was one of them (and the cottage is asked for).
func tap(screen: Vector2, from := Vector3.ZERO, dir := Vector3.ZERO) -> bool:
	var hit := (bar.visible and bar.hit_rect().has_point(screen)) or (icon.visible and icon.hit_rect().has_point(screen))
	if not hit and (icon.visible or bar.visible) and not dir.is_zero_approx():
		var node := _home_node()
		if node != null:
			var inv := node.global_transform.affine_inverse()
			hit = DOOR_BOX.intersects_ray(inv * from, inv.basis * dir) != null
	if hit: enter_requested.emit()
	return hit
