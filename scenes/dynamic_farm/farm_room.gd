extends Node
## C-391: a farm's shared room inside the farm scene (SEN-C-305 §2.3; the server's `df-farm:<community>:<parcel>`,
## SEN-C-390, docs/plans/C-390.md): one layer, the owner and up to 8 visitors. The visitor's side (C-391) joins it with
## the room the visit's view named; the owner's side is SEN-C-392's. Built from the rooms' shared pieces
## (parcel_room_online.gd): P0Online over the sign-in token, OnlineCrowd for the others (the nearest 8 full rigs), their
## name tags (the owner's with a small house, D-819 4C), the people pill left of the place chip (LOCK-30, Q-492 R2) and
## SEN-C-330's safety layer (room_safety.gd: the pill's drawer, titled `<owner>'s farm`, and the name card on a tap on
## another player's figure, Q-492 R5).
##
## Positions on the wire are the parcel's metres from its grid's corner: x = the scene's x + centre.x × cell, z = the
## scene's z − centre.y × cell (x east, z south negative; the scene's own are centred on the grid, farm_walk.gd point()),
## so every parcel up to the largest (544 cells) lies inside the server's `online.farm.bounds` [-40, 480, -480, 40].
## Owner and visitors use the same, whoever is in whose farm. The crowd stands at that corner in the scene.
##
## The room refusing the join (VISIT_FULL, VISIT_UNAVAILABLE: the visit was let in by the view a moment before, then
## the farm filled or visits went off) or the server taking the visitor out (`departed`, VISIT_ENDED: visits turned off,
## a block, the owner's account gone) emits `ended(line)`: the scene goes back to the map, which says the line
## (C-327#33: `<owner>'s farm is full · try again later`, `Can't visit this farm right now`, `The visit has ended`).
## Leaving the room (close(): the scene goes, the app goes to the background) drops the drawers and cards.

signal ended(line: String)

const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const RoomSafety := preload("res://scenes/dynamic_farm/room_safety.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const Visit := preload("res://modules/dynamic_farm/parcel_visit.gd")
const OnlineCrowd := preload("res://modules/net/online_crowd.gd")
## The people pill sits this far left of the place chip (D-819 1A / 4C).
const PILL_GAP := 8.0

var online: P0Online
var crowd: Node3D
var tags: RoomOnline.NameTags
var safety: Control
var pill: RoomOnline.PeoplePill
var room_id := ""
var owner_name := ""
## () -> {position: Vector3 (the scene's), facing: Vector3, moving: bool}: the player, read at the send rate and a frame.
var body := Callable()
## The scene's position of the grid's corner, the room's (0, 0).
var corner := Vector3.ZERO
## The signed-in ApiClient the room and its safety layer talk through (Block, Report).
var client: ApiClient
var _ended := false

## The scene's position of the parcel grid's corner (`walk`: FarmWalk), where the room's 0, 0 is.
static func corner_of(walk: RefCounted) -> Vector3:
	return Vector3(-walk.center_grid.x * walk.cell_m, 0.0, walk.center_grid.y * walk.cell_m)

## A scene position in the room's metres.
static func to_room(at: Vector3, corner_: Vector3) -> Vector3:
	return Vector3(at.x - corner_.x, 0.0, at.z - corner_.z)

## `scene` holds the crowd (the farm scene's world); `hud` (its CanvasLayer) the tags (`tags_at` its index there: over the world's touch,
## under the top bar) and the safety layer (on top). `view` is the visit's (parcel_visit.gd): its room and owner.
func setup(scene: Node3D, walk: RefCounted, hud: Node, tags_at: int, view: Dictionary, connection: P0Online,
		api_client: ApiClient = null) -> void:
	name = "FarmRoom"
	client = api_client
	room_id = str(view.get("room", ""))
	owner_name = Visit.owner_name(view)
	corner = corner_of(walk)
	crowd = OnlineCrowd.new()
	crowd.name = "RoomCrowd"
	crowd.show_health = false
	crowd.height_of = func(_id: int) -> float: return 0.0
	crowd.position = corner
	scene.add_child(crowd)
	tags = RoomOnline.NameTags.new()
	tags.home_player = Visit.owner_handle(view)
	tags.theme = UiKit.theme()
	hud.add_child(tags)
	hud.move_child(tags, clampi(tags_at, 0, hud.get_child_count() - 1))
	pill = RoomOnline.PeoplePill.new()
	pill.set_anchors_preset(Control.PRESET_TOP_LEFT)
	pill.theme = UiKit.theme()
	hud.add_child(pill)
	safety = RoomSafety.new()
	hud.add_child(safety)
	safety.safe_bottom = RoomOnline.safe_bottom(hud.get_viewport().get_visible_rect().size.y)
	pill.pressed.connect(open_people)
	attach(connection)

## The connection (tests hand in one with a fake transport): the crowd, our position, the pill, the safety layer.
func attach(o: P0Online) -> void:
	online = o
	o.crowd = crowd
	o.source = _source
	add_child(o)
	o.roster_changed.connect(_show_people)
	o.joined.connect(func(_i): _show_people())
	o.connection_changed.connect(func(_c): _show_people.call_deferred())
	o.failed.connect(_on_failed)
	o.departed.connect(func(_code): _end(Visit.ENDED_LINE))
	safety.setup(o, SafetyApi.new(client), "")
	safety.title = Visit.FARM_TITLE % owner_name

## Joins at the player's place.
func start() -> void:
	var p: Dictionary = body.call() if body.is_valid() else {}
	var at := to_room(p.get("position", Vector3.ZERO), corner)
	online.start(room_id, Vector2(at.x, at.z))

func _source() -> Dictionary:
	var p: Dictionary = body.call() if body.is_valid() else {}
	var facing: Vector3 = p.get("facing", Vector3.BACK)
	return {"position": to_room(p.get("position", Vector3.ZERO), corner), "yaw": atan2(facing.x, facing.z),
		"action": "run" if bool(p.get("moving", false)) else "idle"}

## One frame: the others move and their tags follow (`hidden`: a page is over the farm).
func step(dt: float, hidden := false) -> void:
	if crowd == null: return
	var p: Dictionary = body.call() if body.is_valid() else {}
	crowd.step(dt, to_room(p.get("position", Vector3.ZERO), corner))
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	tags.step(crowd, cam, crowd.height_of, hidden)

## How many are in the room, the player included (0 while not joined).
func people_count() -> int: return RoomOnline.people_count(online)

func _show_people() -> void:
	if pill != null: pill.set_count(people_count())

## The pill left of the place chip, `PILL_GAP` apart, its middle on the chip's.
func place_pill(chip: Control) -> void:
	if pill == null or chip == null: return
	var size := pill.get_combined_minimum_size()
	pill.size = size
	var chip_box := Rect2(chip.position, chip.size)
	pill.position = Vector2(chip_box.position.x - PILL_GAP - size.x, chip_box.position.y + (chip_box.size.y - size.y) * 0.5)

func open_people() -> void:
	if safety != null: safety.open_people()

## A tap the room takes (another player's figure: their name card).
func pick(screen: Vector2) -> bool:
	return safety != null and safety.pick(screen)

## Android Back closes the room's top layer first; false when none was open.
func back() -> bool:
	return safety != null and safety.back()

func is_open() -> bool: return safety != null and safety.is_open()

## The drawers and cards close (the app went to the background, a page covers the farm).
func close_layers() -> void:
	if safety != null: safety.close()

## The room is left for good.
func close() -> void:
	close_layers()
	if online != null: online.stop()

func _on_failed(code: String) -> void:
	if code == Visit.FULL or code == Visit.UNAVAILABLE: _end(Visit.refusal_line(code, owner_name))

func _end(line: String) -> void:
	if _ended: return
	_ended = true
	close()
	ended.emit(line)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED: close_layers()
