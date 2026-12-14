extends "res://scenes/dynamic_farm/stall_key.gd"
## The Aquatic Park pier's tackle stall (SEN-C-778; final plan §14 R48, owner SEN-Q-1201; LOCK-19 reconsidered for the
## dynamic farm on SEN-Q-1231 ②; LOCK-16 unchanged: no keeper, LOCK-33 unchanged: the pier is a post, not an enterable POI).
## Rods and baits (the rules' `economy.shops.tackle_stall`) are sold here instead of at Jasmine's. Unmanned as the home
## stall: P0's rod icon, the `Tackle Stall` strip, tapped the LOCK-07 v2 way (stall_key.gd); the player walks up to its
## front and its panel opens (parcel_pier.gd open_tackle_stall, ParcelTown TACKLE_STALL).
## Where it stands: on the deck by the way in, on the left as one arrives (OFFSET from the model's `Entrance` marker),
## turned to face the walk across the deck, clear of the fishing band (`stand_polygon` starts 2 m further in). It is the
## Washington Square market's fish stall (assets/rooms/market_plaza/stall_fish.glb, 2 × 1.6 m) at SCALE. Its footprint
## (foot()) is taken out of the deck's walk grid, so no one walks through it; a pier whose deck does not hold the whole
## footprint (the plain stand-in pier) has no stall.

const ID := "tackle_stall"
## `Tackle Stall`, as PM finalised it on SEN-C-778#6 (C-45).
const NAME := "Tackle Stall"
const ICON := "res://assets/p0/icons/rod.svg"
const MODEL := "res://assets/rooms/market_plaza/stall_fish.glb"
const PROP := "TackleStall"
## From the `Entrance` marker (metres, the pier's frame): its middle on the deck.
const OFFSET := Vector3(-1.25, 0.0, -1.1)
## A quarter turn: the stall's front (+Z) faces +X, across the deck toward the walk.
const TURN := PI * 0.5
const SCALE := 0.55
## The model's own footprint (2 × 1.6 m, its middle on the origin) and the walk's room kept round it.
const SIZE := Vector2(2.0, 1.6)
const CLEAR_M := 0.1
## In the stall's own frame (unscaled model metres): the button over its awning, the box a tap on it hits.
const BADGE := Vector3(0.0, 3.0, 0.2)
const STALL_BOX := AABB(Vector3(-1.0, 0.0, -0.8), Vector3(2.0, 2.6, 1.6))

var body   # parcel_pier.gd
var node: Node3D

func _init(body_) -> void:
	super(ID, ICON, NAME)
	body = body_
	badge = BADGE
	box = STALL_BOX

## The stall's transform on the pier for the deck's entrance, scaled and turned.
static func placement(entrance: Vector3) -> Transform3D:
	var at := Vector3(entrance.x, 0.0, entrance.z) + OFFSET
	return Transform3D(Basis(Vector3.UP, TURN).scaled(Vector3.ONE * SCALE), at)

## The stall's footprint on the deck (x, z), its walk room CLEAR_M round it, as a polygon.
static func foot(entrance: Vector3) -> PackedVector2Array:
	var t := placement(entrance)
	var half := SIZE * 0.5 + Vector2.ONE * (CLEAR_M / SCALE)
	var out := PackedVector2Array()
	for c: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]:
		var w := t * Vector3(c.x, 0.0, c.y)
		out.append(Vector2(w.x, w.z))
	return out

## Whether the deck (`walk`, the pier's walk_polygon) holds the stall's whole footprint by `entrance`.
static func fits(entrance: Vector3, walk: PackedVector2Array) -> bool:
	for p: Vector2 in foot(entrance):
		if not Geometry2D.is_point_in_polygon(p, walk): return false
	return true

## Puts the stall on `pier` (once): its model at placement(); false when the deck does not hold it.
func build(pier: Node3D, entrance: Vector3, walk: PackedVector2Array) -> bool:
	if node != null: return true
	if not fits(entrance, walk) or not ResourceLoader.exists(MODEL): return false
	node = (load(MODEL) as PackedScene).instantiate()
	node.name = PROP
	node.transform = placement(entrance)
	for m: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		m.material_override = preload("res://assets/dynamic_farm/gathering/stall.tres")
	pier.add_child(node)
	return true

## Where the player stands to buy: in front of the stall on the deck (scene space).
func stand_point() -> Vector3:
	if node == null: return Vector3.INF
	return node.global_transform * Vector3(0.0, 0.0, SIZE.y * 0.5 + 1.2)

func frame() -> Node3D: return node

func screen_point(world: Vector3) -> Vector2:
	return body.cam.unproject_position(world) if body.cam != null else Vector2.INF
