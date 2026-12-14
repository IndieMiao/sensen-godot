extends "res://scenes/dynamic_farm/stall_key.gd"
## The home stall by the cottage (SEN-C-778; final plan §14 R47, owner SEN-Q-1201; LOCK-17 reconsidered for the dynamic
## farm on SEN-Q-1231): an unmanned stall at the cottage's door selling the three starter seeds and a little Timber and
## Stone (the rules' `economy.shops.home_stall`); selling stays Jasmine's. As LOCK-17 has it, a facility with no keeper and
## no greeting, tapped the LOCK-07 v2 way as the cottage's door (cottage_door.gd; stall_key.gd): P0's Home Stall icon, the
## `Home Stall` strip; the player walks up to it and its panel opens (dynamic_farm.gd open_home_stall, ParcelTown
## HOME_STALL). Only the owner's own farm has it.
## The stall stands in the cottage's own 3×3 footprint (2.4 m), at its front right under the window, clear of the door,
## its step and the sill's dressing (x −0.53…0.74): a produce crate with a basket on it, from the Washington Square
## market's own props (assets/rooms/market_plaza), scaled down. It takes no cell of its own and moves, turns and goes with
## the cottage; the player walks round it as round the sill (the cottage's walls stop them, FarmBuilding.KINDS).

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const ID := "home_stall"
## LOCK-17's name (`Home Stall`, q(306)).
const NAME := "Home Stall"
const ICON := "res://assets/p0/icons/homestead_stall.svg"
const PROP := "HomeStall"
const CRATE := "res://assets/rooms/market_plaza/produce_crate.glb"
const BASKET := "res://assets/rooms/market_plaza/basket.glb"
## In the cottage model's frame (pivot on the footprint's middle, +Z the front): the crate's middle on the ground, its scale
## (0.62 × 0.44 m → 0.36 × 0.26 m; the footprint's front right corner left free is x 0.76…1.2, z 0.885…1.2).
const CRATE_AT := Vector3(0.97, 0.0, 1.035)
const CRATE_SCALE := 0.58
const BASKET_AT := Vector3(0.98, 0.25, 1.02)
const BASKET_SCALE := 0.42
## The button rides just over the crate; a tap on the crate itself (this box, the cottage's frame) also opens it.
const BADGE := Vector3(0.97, 0.75, 1.04)
const STALL_BOX := AABB(Vector3(0.76, 0.0, 0.88), Vector3(0.44, 0.6, 0.32))

var body   # dynamic_farm.gd

func _init(body_) -> void:
	super(ID, ICON, NAME)
	body = body_
	badge = BADGE
	box = STALL_BOX

## The stall's 3D prop, in the cottage model's frame (a child of the cottage's node).
static func prop() -> Node3D:
	var root := Node3D.new()
	root.name = PROP
	var crate: Node3D = load(CRATE).instantiate()
	crate.name = "Crate"
	crate.position = CRATE_AT
	crate.scale = Vector3.ONE * CRATE_SCALE
	root.add_child(crate)
	var basket: Node3D = load(BASKET).instantiate()
	basket.name = "Basket"
	basket.position = BASKET_AT
	basket.rotation.y = -0.35
	basket.scale = Vector3.ONE * BASKET_SCALE
	root.add_child(basket)
	for m: GeometryInstance3D in root.find_children("*", "GeometryInstance3D", true, false):
		m.material_override = preload("res://assets/dynamic_farm/gathering/stall.tres")
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

## The cottage's node with the stall standing at it (added the first time a cottage node is seen), or null.
func frame() -> Node3D:
	var farm: Dictionary = body.farm_state()
	var home := ParcelFarm.home_building(farm)
	var node: Node3D = body.building_node(int(home.get("id", -1))) if not home.is_empty() else null
	if node != null and node.get_node_or_null(PROP) == null: node.add_child(prop())
	return node

func screen_point(world: Vector3) -> Vector2: return body.screen_point(world)

## Where the stall stands on the farm (scene space), or INF without a cottage.
func stall_point() -> Vector3:
	var node := frame()
	return node.global_transform * CRATE_AT if node != null else Vector3.INF

## The cottage's front cell nearest the stall: where the player walks to (they stand just outside it); null without one.
func stand_cell() -> Variant:
	var at := stall_point()
	if at == Vector3.INF: return null
	var best = null
	var gap := INF
	for cell: Vector2i in Space.door_row(body.farm_state()):
		var d: float = (body.cell_point(cell) as Vector3).distance_squared_to(at)
		if d < gap:
			gap = d
			best = cell
	return best
