extends Control
## An unmanned stall's world key (SEN-C-778; LOCK-07 v2 facility, LOCK-17's stall with no keeper): the home stall by the
## cottage (home_stall.gd) and the pier's tackle stall (tackle_stall.gd). Within about NEAR_M the stall shows its icon
## button; in reach (OPEN_M) it opens into its name strip; the button, the strip or the stall itself (`box`) take the tap
## and `open_requested` asks the scene to walk the player up and open its panel (ParcelTown's stall). Nothing shows while
## the scene says it may not (a mode or an overlay holds the screen).
## A subclass says where the stall stands: frame() (the node `badge` and `box` are in, null without a stall) and
## screen_point() (scene to screen).
signal open_requested

const NEAR_M := 8.0
const OPEN_M := 2.6

var icon: UiWorldIconButton
var bar: UiWorldNameBar
## In frame()'s space: where the button rides, and the box a tap on the stall itself hits.
var badge := Vector3.ZERO
var box := AABB()
var _open := false

func _init(id: String, icon_path: String, text: String) -> void:
	name = "%sKey" % id.to_pascal_case()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon = UiWorldIconButton.new()
	icon.name = "Icon_%s" % id
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.icon = load(icon_path)
	icon.visible = false
	add_child(icon)
	bar = UiWorldNameBar.new()
	bar.name = "Strip_%s" % id
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.icon = icon.icon
	bar.text = text
	bar.visible = false
	add_child(bar)

## The node whose frame `badge` and `box` are in, or null when there is no stall.
func frame() -> Node3D: return null

## A scene point on the screen (canvas units).
func screen_point(_world: Vector3) -> Vector2: return Vector2.INF

## Each frame: where the button sits, whether it shows, whether it opens (the player in reach).
func refresh(player: Vector3, allowed: bool) -> void:
	var node := frame()
	if node == null or not allowed:
		icon.visible = false
		bar.visible = false
		_open = false
		return
	var at: Vector3 = node.global_transform * badge
	var flat := Vector2(at.x - player.x, at.z - player.z).length()
	var screen := screen_point(at)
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

## A tap on the button, the strip or the stall (the ray from `from` along `dir`): true when it was one of them (and the
## stall is asked for).
func tap(screen: Vector2, from := Vector3.ZERO, dir := Vector3.ZERO) -> bool:
	var hit := (bar.visible and bar.hit_rect().has_point(screen)) or (icon.visible and icon.hit_rect().has_point(screen))
	if not hit and (icon.visible or bar.visible) and not dir.is_zero_approx():
		var node := frame()
		if node != null:
			var inv := node.global_transform.affine_inverse()
			hit = box.intersects_ray(inv * from, inv.basis * dir) != null
	if hit: open_requested.emit()
	return hit
