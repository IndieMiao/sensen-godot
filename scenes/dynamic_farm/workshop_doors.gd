extends Control
## SEN-C-777 (C-748 final §8; LOCK-07 v2 and LOCK-11 reused, as the cottage's door, cottage_door.gd): the processing buildings
## and the workbench on the farm are facilities. Within about 8 m each shows its icon button over its roof; the nearest in reach
## opens into its name strip with one fact (`Mill · 2 ready`, `Oven · 42m left`). Goods done and waiting turn its button and
## strip into the READY badge (LOCK-11). The button, the strip or the building itself take the tap: the player walks up to it
## and its panel opens (dynamic_farm.gd open_workshop, workshop_panel.gd). None while a mode holds the screen or an overlay is up.
signal open_requested(building: int)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const NEAR_M := 8.0
## In reach: the player within this of the building's middle (a 3×3 building is 2.4 m across).
const OPEN_M := 3.0
## The button over the roof (m above the footprint's middle): the stand-in houses are 2.1–2.7 m high, the workbench's chest 1 m.
const BADGE_Y := {"workbench": 1.3}
const BADGE_Y_DEFAULT := 2.9
## Each type's P0 facility icon until their own art.
const ICONS := {"mill": "deco_windmill", "workbench": "workbench", "oven": "stove", "jam_pot": "pot", "dairy": "cabinet", "loom": "fiber",
	"tea_house": "dish_fruit_tea", "press": "kitchen"}

var body   # dynamic_farm.gd
## Building id → {icon: UiWorldIconButton, bar: UiWorldNameBar, open: bool}.
var doors := {}

func _init(body_) -> void:
	body = body_
	name = "WorkshopDoors"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## The processing buildings standing now: [{id, type}].
func workshops() -> Array:
	var rules := ParcelFarm.rules()
	var out: Array = []
	for b: Dictionary in ParcelFarm.buildings_of(body.farm_state()):
		if not Processing.workshop_skill(rules, str(b.type)).is_empty(): out.append(b)
	return out

func _door(b: Dictionary) -> Dictionary:
	var id := int(b.id)
	if doors.has(id): return doors[id]
	var icon := UiWorldIconButton.new()
	icon.name = "Icon_%d" % id
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.icon = P0Logic.icon(str(ICONS.get(str(b.type), "workbench")))
	icon.visible = false
	add_child(icon)
	var bar := UiWorldNameBar.new()
	bar.name = "Strip_%d" % id
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.icon = icon.icon
	bar.text = str(Building.kind(str(b.type)).get("name", ""))
	bar.visible = false
	add_child(bar)
	doors[id] = {"icon": icon, "bar": bar, "open": false}
	return doors[id]

## Each frame: where the buttons sit, which show, which one opens (the nearest in reach), their state and fact.
func refresh(player: Vector3, allowed: bool, now: int) -> void:
	var standing := {}
	var nearest := -1
	var best := INF
	var spots := {}
	var list: Array = workshops() if allowed else []
	for b: Dictionary in list:
		var node: Node3D = body.building_node(int(b.id))
		if node == null: continue
		var at: Vector3 = node.global_transform * Vector3(0.0, float(BADGE_Y.get(str(b.type), BADGE_Y_DEFAULT)), 0.0)
		var mid: Vector3 = node.global_position
		var flat := Vector2(mid.x - player.x, mid.z - player.z).length()
		var screen: Vector2 = body.screen_point(at)
		if flat > NEAR_M or not get_viewport_rect().has_point(screen): continue
		standing[int(b.id)] = b
		spots[int(b.id)] = screen
		if flat <= OPEN_M and flat < best:
			best = flat
			nearest = int(b.id)
	for id in doors.keys():
		if not standing.has(id):
			doors[id].icon.visible = false
			doors[id].bar.visible = false
			doors[id].open = false
	for id: int in standing:
		var d := _door(standing[id])
		var b: Dictionary = standing[id]
		var ready := Processing.goods_ready(b, now)
		var left := Processing.queue_end(b, now) - now
		var state := UiStatusBadge.State.READY if ready > 0 else -1
		var icon: UiWorldIconButton = d.icon
		var bar: UiWorldNameBar = d.bar
		icon.status = state
		bar.status = state
		bar.fact = Copy.strip_fact(ready, left)
		icon.place_at(spots[id])
		if id == nearest:
			bar.anchor_at(spots[id])
			if not d.open:
				bar.set_openness(0.0)
				bar.visible = true
				bar.expand()
			icon.visible = false
			d.open = true
		else:
			bar.visible = false
			icon.visible = true
			d.open = false

## A tap on a button, a strip or a building: true when it was one of them (and that building's panel is asked for).
func tap(screen: Vector2, from := Vector3.ZERO, dir := Vector3.ZERO) -> bool:
	for id: int in doors:
		var d: Dictionary = doors[id]
		if (d.bar.visible and d.bar.hit_rect().has_point(screen)) or (d.icon.visible and d.icon.hit_rect().has_point(screen)):
			open_requested.emit(id)
			return true
	if dir.is_zero_approx(): return false
	for id: int in doors:
		var d: Dictionary = doors[id]
		if not (d.icon.visible or d.bar.visible): continue
		var node: Node3D = body.building_node(id)
		if node == null: continue
		var inv := node.global_transform.affine_inverse()
		if AABB(Vector3(-1.1, 0.0, -1.1), Vector3(2.2, 2.4, 2.2)).intersects_ray(inv * from, inv.basis * dir) != null:
			open_requested.emit(id)
			return true
	return false
