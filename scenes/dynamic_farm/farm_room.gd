extends Node
## C-392: the farm owner's side of farm visits (SEN-C-327 D-819 4D / 4E, Q-492 R3 / R5; the server is C-390,
## docs/plans/C-390.md). On one's own parcel, signed in, the farm joins its own visitor room `df-farm:<community>:<parcel>`
## (the owner always gets in, visits on or off) so the visitors walk on the farm and see the owner:
## - the visitors walk here (OnlineCrowd, as at the pier) with their names over their heads (parcel_room_online.gd NameTags);
##   the owner's own figure has none;
## - no people pill on one's own farm (R3): the owner deals with visitors through their name tags, the visit notice and
##   the name card;
## - someone coming in shows one notice for 3 s under the HUD: `%s is visiting`; several within the same second, one notice
##   (`%s and %s are visiting`, `%s and %d others are visiting`). Each person once while they stay: the room coming back
##   after a reconnect says nothing for those still there; leaving says nothing; one who left and comes again is told again;
## - a tap on a visitor's figure opens their name card (C-330's room_safety.gd: the name, Block / Report); Block asks
##   first and, kept, the server sends that visitor back to the map (C-390), their figure and name go with the room's `left`.
## Coordinates (C-392#7, C-392#10; the same as SEN-C-391's visitor side): the room's metres have their origin at the grid's
## corner — room x = scene x + center_grid.x × cell_m, room z = scene z − center_grid.y × cell_m (the scene's are centred on
## the grid, farm_walk.gd point()) — inside the server's box online.farm.bounds [-40, 480, -480, 40] (C-390). `origin` is that
## corner in the scene; the crowd stands there, so the room's positions it keeps draw where they are on the farm.
## Every text is C-327#33's final copy (C-45).

const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const RoomSafety := preload("res://scenes/dynamic_farm/room_safety.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const OnlineCrowd := preload("res://modules/net/online_crowd.gd")

const VISITING_ONE := "%s is visiting"
const VISITING_TWO := "%s and %s are visiting"
const VISITING_MANY := "%s and %d others are visiting"
## D-819 4D: the notice stays 3 s; arrivals this close together share one notice.
const NOTICE_S := 3.0
const MERGE_MS := 1000

## The room (P0Online), the visitors walking (OnlineCrowd), their names (NameTags) and Block / Report (room_safety.gd).
var online: P0Online
var crowd: Node3D
var tags: RoomOnline.NameTags
var safety: Control
var room_id := ""
## The room's (0, 0) in the scene: the grid's corner (corner()).
var origin := Vector3.ZERO
var arrivals := Arrivals.new()
var clock := Callable()   # tests: the ms clock the notices merge on

## Who has been told about (handle → true) and the notice being put together.
class Arrivals extends RefCounted:
	var told := {}
	var batch: Array = []
	var batch_at := -MERGE_MS * 2

	## The members as the room lists them now (id → member, the owner `self_id` among them): the notice to show for
	## those who came ("" for none). Only on a roster as the server has it (joined): a dropped connection says nothing.
	func update(members: Dictionary, self_id: int, now_ms: int) -> String:
		var here := {}
		var names := {}
		for id in members:
			if int(id) == self_id: continue
			var m: Dictionary = members[id]
			var handle := str(m.get("player", ""))
			if handle == "": continue
			here[handle] = true
			names[handle] = RoomSafety.shown_name(m)
		for handle in told.keys():
			if not here.has(handle): told.erase(handle)   # gone: coming again is a new visit
		var came: Array = []
		for handle in here:
			if told.has(handle): continue
			told[handle] = true
			came.append(names[handle])
		if came.is_empty(): return ""
		if now_ms - batch_at > MERGE_MS or batch.is_empty():
			batch = []
			batch_at = now_ms
		batch.append_array(came)
		return text(batch)

	static func text(who: Array) -> String:
		if who.is_empty(): return ""
		if who.size() == 1: return VISITING_ONE % str(who[0])
		if who.size() == 2: return VISITING_TWO % [str(who[0]), str(who[1])]
		return VISITING_MANY % [str(who[0]), who.size() - 1]

## The grid's corner in a farm's scene metres (`walk`: farm_walk.gd, its center_grid and cell_m): the room's (0, 0).
static func corner(walk: RefCounted) -> Vector3:
	var centre: Vector2 = walk.get("center_grid")
	var cell := float(walk.get("cell_m"))
	return Vector3(-centre.x * cell, 0, centre.y * cell)

## A scene point in the room's metres (x and z; y as it is).
func to_room(p: Vector3) -> Vector3:
	return p - origin

## Builds the room's pieces: the crowd under `world` (the farm's scene root) at `origin_` (corner()), the names over the scene
## in `hud` (under the top bar and the farm's controls: `names_at` its index there) and Block / Report over everything in
## `hud`, its notices' bottom edge at `toast_bottom` (under the top bar). `client` is the signed-in ApiClient.
func setup(world: Node3D, hud: Node, names_at: int, toast_bottom: float, client: ApiClient, room: String,
		origin_ := Vector3.ZERO) -> void:
	name = "FarmRoom"
	room_id = room
	origin = origin_
	var c := OnlineCrowd.new()
	c.name = "Visitors"
	c.show_health = false
	c.position = origin
	crowd = c
	world.add_child(crowd)
	tags = RoomOnline.NameTags.new()
	hud.add_child(tags)
	hud.move_child(tags, mini(names_at, hud.get_child_count() - 1))
	var s: Control = RoomSafety.new()
	s.toast_bottom = toast_bottom
	hud.add_child(s)
	s.safe_bottom = RoomOnline.safe_bottom(s.get_viewport().get_visible_rect().size.y) if s.is_inside_tree() else 0.0
	safety = s
	if client != null: attach(RoomOnline.connection(client), SafetyApi.new(client))

## Wires a room connection (tests hand in one with a fake transport) and Block / Report's server to the farm.
func attach(o: P0Online, api: RefCounted) -> void:
	online = o
	o.name = "Room"
	o.crowd = crowd
	add_child(o)
	o.roster_changed.connect(_on_roster)
	safety.call("setup", o, api, "")

## Joins the farm's room where the owner stands; `source` says where they are (scene metres) and what they do. The room
## gets both in its own metres.
func start(at: Vector3, source: Callable) -> void:
	if online == null or room_id == "": return
	online.source = func() -> Dictionary:
		var s: Dictionary = source.call()
		s.position = to_room(s.get("position", Vector3.ZERO))
		return s
	var p := to_room(at)
	online.start(room_id, Vector2(p.x, p.z))

## One frame: the visitors walk, their names follow them (down while `hidden`: a page over the farm).
func step(dt: float, owner_at: Vector3, cam: Camera3D, hidden := false) -> void:
	if crowd == null: return
	var p := to_room(owner_at)
	crowd.call("step", dt, p)
	tags.step(crowd, cam, Callable(), hidden)
	if online != null: online.spawn_at = Vector2(p.x, p.z)   # a rejoin puts the owner where they are

func _on_roster() -> void:
	if online == null or online.epoch == 0: return
	var said := arrivals.update(online.members, online.self_id, _now_ms())
	if said != "": (safety.get("toast") as ToastLayer).show_toast(said, ToastLayer.Severity.INFO, "", NOTICE_S)

## A tap at a screen point: true when the name card took it (on a visitor's figure, or off an open card).
func pick(screen: Vector2) -> bool:
	return safety != null and bool(safety.call("pick", screen))

## Android Back: closes the name card or the drawer it opened; false when none was open.
func back() -> bool:
	return safety != null and bool(safety.call("back"))

## Anything open (the name card, a confirm or reason drawer): the farm leaves its own taps alone.
func is_open() -> bool:
	return safety != null and bool(safety.call("is_open"))

## A page over the farm (the profile) or the farm going away: the card and its drawers close, nothing kept.
func close() -> void:
	if safety != null: safety.call("close")

## The farm put aside (a page pushed over it: the cottage): out of the room until it comes back, as the pier does.
func hold() -> void:
	close()
	if online != null: online.hold()

func release() -> void:
	if online != null: online.release()

func stop() -> void:
	close()
	if online != null: online.stop()

func _now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()
