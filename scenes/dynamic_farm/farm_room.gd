extends Node
## A farm's shared room inside the farm scene (SEN-C-305 §2.3; the server's `df-farm:<community>:<parcel>`, SEN-C-390,
## docs/plans/C-390.md): one layer, the owner and up to 8 visitors. One script for both sides (C-391#16): the owner's
## (C-392) on one's own parcel, the visitor's (C-391) with the visit's view (setup's `view`).
##
## The owner's side (C-392: SEN-C-327 D-819 4D / 4E, Q-492 R3 / R5). On one's own parcel, signed in, the farm joins its
## own visitor room (the owner always gets in, visits on or off) so the visitors walk on the farm and see the owner:
## - the visitors walk here (OnlineCrowd, as at the pier) with their names over their heads (parcel_room_online.gd NameTags);
##   the owner's own figure has none;
## - no people pill on one's own farm (R3): the owner deals with visitors through their name tags, the visit notice and
##   the name card;
## - someone coming in shows one notice for 3 s under the HUD: `%s is visiting`; several within the same second, one notice
##   (`%s and %s are visiting`, `%s and %d others are visiting`). C-402: 4D's dark glass pill, centred, one line, under the
##   place chip and under the guide bar while that shows (place_notice()). C-407: Block / Report's toasts (`Blocked Leo`,
##   `Report sent`) are the same pill in the same place, and whichever comes later takes the other's place. Each person
##   once while they stay: the room coming back after a reconnect says nothing for those still there; leaving says
##   nothing; one who left and comes again is told again;
## - a tap on a visitor's figure opens their name card (C-330's room_safety.gd: the name, Block / Report); Block asks
##   first and, kept, the server sends that visitor back to the map (C-390), their figure and name go with the room's `left`.
##
## The visitor's side (C-391), joined with the room the visit's view named: the others and the owner walk there, the
## owner's name tag with a small house before it (D-819 4C); the people pill left of the place chip (LOCK-30, Q-492 R2)
## opens SEN-C-330's drawer titled `<owner>'s farm`; a tap on another player's figure opens their name card (Q-492 R5).
## No visit notice here. The room refusing the join (VISIT_FULL, VISIT_UNAVAILABLE: the visit was let in by the view a
## moment before, then the farm filled or visits went off) or the server taking the visitor out (`departed`, VISIT_ENDED:
## visits turned off, a block, the owner's account gone, the parcel given up) emits `ended(line)`: the scene goes back to
## the map, which says the line (C-327#33: `<owner>'s farm is full · try again later`, `Can't visit this farm right now`,
## `The visit has ended`).
##
## Coordinates (C-391#8, C-392#7, C-392#10; the same on both sides): the room's metres have their origin at the grid's
## corner — room x = scene x + center_grid.x × cell_m, room z = scene z − center_grid.y × cell_m (the scene's are centred on
## the grid, farm_walk.gd point()) — inside the server's box online.farm.bounds [-40, 480, -480, 40] (C-390). `origin` is that
## corner in the scene; the crowd stands there, so the room's positions it keeps draw where they are on the farm.
## Every text is C-327#33's final copy (C-45). The app going to the background closes the drawers and cards.
##
## C-398: the fixed emotes in this room, on both sides, as at the pier and Washington Square (C-394, parcel_emotes.gd): a
## tap on the player's own figure while they stand opens the ring of four over the head (the farm decides when: its
## emote_tap / can_emote); a key puts the bubble over the head for 2 s (Wave its clip, the others a hop) and tells the
## room, whose others show it over this player's name tag (the owner's, with its house, for a visitor). Cooldown, bubble,
## the tap outside the ring and the old clients (the join's `emotes`, the server forwarding only to those that named
## them) are C-394's; nothing is added on the screen in words.
## C-828 (SEN-C-826 boards 2 3A / 3B / 4A, the owner's SEN-Q-1329; SEN-C-827's farm channel; LOCK-01 / LOCK-30 as
## revised there): both sides get the room's chat dock (parcel_room_chat.gd, as at the pier and Washington Square): the
## public screen over the input pill and the mic key at the bottom left, its foot 8 over the quick bar (the visitor's farm,
## with no quick bar, at the same height); the public screen takes no touch, so a press there still brings up the
## joystick. Typing goes over the room; the friend icon's chat is the private chat drawer. The owner alone has it too.

## The visitor's side only: the visit is over (refused at the door or ended by the server); `line` is what the map says.
signal ended(line: String)

const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const RoomSafety := preload("res://scenes/dynamic_farm/room_safety.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const Visit := preload("res://modules/dynamic_farm/parcel_visit.gd")
const OnlineCrowd := preload("res://modules/net/online_crowd.gd")
const Emotes := preload("res://modules/dynamic_farm/parcel_emotes.gd")
const RoomChat := preload("res://modules/dynamic_farm/parcel_room_chat.gd")

const VISITING_ONE := "%s is visiting"
const VISITING_TWO := "%s and %s are visiting"
const VISITING_MANY := "%s and %d others are visiting"
## D-819 4D: the notice stays 3 s; arrivals this close together share one notice.
const NOTICE_S := 3.0
const MERGE_MS := 1000
## The visitor's people pill sits this far left of the place chip (D-819 1A / 4C).
const PILL_GAP := 8.0

## The room (P0Online), the others walking (OnlineCrowd), their names (NameTags) and Block / Report (room_safety.gd).
var online: P0Online
var crowd: Node3D
var tags: RoomOnline.NameTags
var safety: Control
## C-398: the emote ring and bubbles (parcel_emotes.gd Layer), over the names, under the farm's keys and top bar.
var emotes: Emotes.Layer
## C-828: the room's chat dock (parcel_room_chat.gd), over the emotes, under the farm's keys and top bar.
var chat: RoomChat
var _client: ApiClient
## The owner's side: the visit notice (4D's pill, ToastLayer.anchor_pill); null on the visitor's.
var notices: ToastLayer
## C-407: where the room's toasts sit (place_notice()): the pill's top edge and the controls it stays under.
var _toast_top := 0.0
var _toast_below: Array = []
var room_id := ""
## The room's (0, 0) in the scene: the grid's corner (corner()).
var origin := Vector3.ZERO
## () -> {position: Vector3 (scene metres), yaw, action}: where the player is and what they do; the room gets it in its
## own metres (_source()). start() may hand in another.
var source := Callable()
var arrivals := Arrivals.new()
var clock := Callable()   # tests: the ms clock the notices merge on
## The visitor's side: the visit's view (parcel_visit.gd), its owner's name and the people pill; empty / null on the owner's.
var view := {}
var owner_name := ""
var pill: RoomOnline.PeoplePill
var _ended := false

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

## The visitor's side: another player's farm, visited (`view`: parcel_visit.gd's).
func visiting() -> bool:
	return not view.is_empty()

## Builds the room's pieces: the crowd under `world` (the farm's scene root) at `origin_` (corner()), the names over the scene
## in `hud` (under the top bar and the farm's controls: `names_at` its index there) and Block / Report over everything in
## `hud`, its notices' bottom edge at `toast_bottom` (under the top bar). `client` is the signed-in ApiClient (null: the
## connection comes through attach()). With `view_` (a visit's view) it is the visitor's side: the people pill in `hud`
## and the owner's house before their name.
func setup(world: Node3D, hud: Node, names_at: int, toast_bottom: float, client: ApiClient, room: String,
		origin_ := Vector3.ZERO, view_ := {}) -> void:
	name = "FarmRoom"
	room_id = room
	origin = origin_
	view = view_
	var c := OnlineCrowd.new()
	c.name = "Visitors"
	c.show_health = false
	c.position = origin
	crowd = c
	world.add_child(crowd)
	c.download_failed.connect(_download_failed)
	tags = RoomOnline.NameTags.new()
	hud.add_child(tags)
	hud.move_child(tags, mini(names_at, hud.get_child_count() - 1))
	emotes = Emotes.Layer.new()
	emotes.tags = tags
	emotes.crowd = crowd
	hud.add_child(emotes)
	hud.move_child(emotes, tags.get_index() + 1)
	chat = RoomChat.new()
	chat.tags = tags
	chat.emotes = emotes
	chat.theme = UiKit.theme()
	hud.add_child(chat)
	hud.move_child(chat, emotes.get_index() + 1)
	chat.top_limit = toast_bottom - UiTokens.SIZE_TOAST_MIN_H
	_client = client
	if visiting():
		owner_name = Visit.owner_name(view)
		c.height_of = func(_id: int) -> float: return 0.0
		tags.home_player = Visit.owner_handle(view)
		tags.theme = UiKit.theme()
		pill = RoomOnline.PeoplePill.new()
		pill.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pill.theme = UiKit.theme()
		hud.add_child(pill)
		pill.pressed.connect(open_people)
	if not visiting():
		notices = ToastLayer.new()
		notices.name = "VisitNotice"
		notices.theme = UiKit.theme()
		hud.add_child(notices)
	_toast_top = toast_bottom - UiTokens.SIZE_TOAST_MIN_H
	var s: Control = RoomSafety.new()
	s.toast_bottom = toast_bottom
	s.tags = tags   # C-565: the name card's tail over the name tag; the visit notice makes way for the card too
	if notices != null: s.other_toasts = [notices]
	hud.add_child(s)
	s.safe_bottom = RoomOnline.safe_bottom(s.get_viewport().get_visible_rect().size.y) if s.is_inside_tree() else 0.0
	chat.safe_bottom = s.safe_bottom
	safety = s
	if notices != null: notices.anchor_pill(_toast_top)
	if s.is_node_ready(): _pair_toasts()
	else: s.ready.connect(_pair_toasts, CONNECT_ONE_SHOT)   # its toast layer comes with its _ready
	if client != null: attach(RoomOnline.connection(client), SafetyApi.new(client))

## C-402: the visit notice's top edge (canvas units: under the place chip) and the controls it stays under while they
## show (the farm's guide bar), so it never covers them (V-1436). C-407: Block / Report's toast too, in the same place.
func place_notice(top: float, below: Array = []) -> void:
	_toast_top = top
	_toast_below = below
	for t in [notices, safety_toast()]:
		if t != null: (t as ToastLayer).anchor_pill(top, below)

## SEN-C-427: a part a visitor (or the host) wears could not be downloaded (OnlineCrowd.download_failed); they keep its
## slot's default part and the player stays where they are. In the room's notice place: the visit notice's layer on the
## owner's side, Block / Report's on the visitor's.
func _download_failed(text: String) -> void:
	var t: ToastLayer = notices if notices != null else safety_toast()
	if t != null: t.show_toast(text, ToastLayer.Severity.REFUSED)

## Block / Report's toast (room_safety.gd's layer); null before that layer is ready.
func safety_toast() -> ToastLayer:
	return safety.get("toast") as ToastLayer if safety != null else null

## C-407 (D-819 2C / 2D / 2F, V-1458): Block / Report's toast is the visit notice's pill, in its place; one shows at a
## time, the newer in place of the older (as when both were one layer). Each keeps its layer: the notice under the name
## card and its drawers, Block / Report's over them.
func _pair_toasts() -> void:
	var t := safety_toast()
	if t == null: return
	t.anchor_pill(_toast_top, _toast_below)
	if notices == null: return
	notices.shown.connect(func(_text: String, _severity: int): t.dismiss())
	t.shown.connect(func(_text: String, _severity: int): notices.dismiss())

## Wires a room connection (tests hand in one with a fake transport) and Block / Report's server to the farm.
func attach(o: P0Online, api: RefCounted) -> void:
	online = o
	o.name = "Room"
	o.crowd = crowd
	o.source = _source
	add_child(o)
	o.roster_changed.connect(_on_roster)
	emotes.attach(o)
	safety.call("setup", o, api, "")
	chat.attach(o, safety, "", _client)   # before the join: it names the channel (the age page's say, SEN-Q-835 D4)
	if visiting():
		o.joined.connect(func(_i): _show_people())
		o.connection_changed.connect(func(_c): _show_people.call_deferred())
		o.failed.connect(_on_failed)
		o.departed.connect(func(_code): _end(Visit.ENDED_LINE))
		safety.set("title", Visit.FARM_TITLE % owner_name)

## Joins the farm's room where the player stands (`at`, scene metres); `source_` (else `source`) says where they are and
## what they do. The room gets both in its own metres.
func start(at: Vector3, source_ := Callable()) -> void:
	if online == null or room_id == "": return
	if source_.is_valid(): source = source_
	var p := to_room(at)
	online.start(room_id, Vector2(p.x, p.z))

## The player as the room sends it (its metres).
func _source() -> Dictionary:
	var s: Dictionary = source.call() if source.is_valid() else {}
	s.position = to_room(s.get("position", origin))
	return s

## One frame: the others walk, their names follow them (down while `hidden`: a page over the farm).
func step(dt: float, player_at: Vector3, cam: Camera3D, hidden := false) -> void:
	if crowd == null: return
	var p := to_room(player_at)
	crowd.call("step", dt, p)
	tags.step(crowd, cam, crowd.get("height_of"), hidden)
	if online != null: online.spawn_at = Vector2(p.x, p.z)   # a rejoin puts the player where they are

## C-398: one frame of the emotes: `box` is the player's own figure on the screen (Emotes.figure_box); `allowed` whether
## the ring may stay open (standing, nothing over the farm); `hidden` takes the bubbles and ring down with the names.
func step_emotes(dt: float, box: Rect2, allowed: bool, hidden := false) -> void:
	if emotes == null: return
	if emotes.ring_open and (not allowed or hidden): emotes.close_ring()
	emotes.visible = not hidden
	emotes.step(dt, Emotes.head_of(box) if box.has_area() else Vector2.INF)

## C-828: one frame of the chat dock: `head` the player's own head on the screen; `hidden` (a page or a mode over the
## farm) ends typing and takes the dock down with the names.
func step_chat(head: Vector2, hidden := false) -> void:
	if chat == null: return
	chat.self_head = head
	if hidden: chat.end_typing()
	chat.visible = not hidden

## C-398: a tap that was on the player's own figure (`box`; down at `start`, up at `end`, held `held_ms`) opens the ring
## over the head; true when it did (the tap goes nowhere else). The farm says whether the player may emote now.
## C-733: not when the tap is on another player first (their name tag, or their figure nearer the camera than the
## player's own, whose feet are `own_depth` from it; room_safety.gd other_first at `start`, where the farm's pick looks):
## then the farm's pick opens their name card.
func emote_tap(box: Rect2, start: Vector2, end: Vector2, held_ms: int, own_depth: float) -> bool:
	if emotes == null or emotes.ring_open or is_open(): return false
	if not Emotes.self_tap(box, start, end, held_ms): return false
	if safety != null and bool(safety.call("other_first", start, own_depth)): return false
	emotes.open_ring(Emotes.head_of(box))
	return true

## C-398: Android Back folds an open ring; false when none was open.
func fold_emotes() -> bool:
	if emotes == null or not emotes.ring_open: return false
	emotes.close_ring()
	return true

func _on_roster() -> void:
	_show_people()
	if visiting() or online == null or online.epoch == 0: return
	var said := arrivals.update(online.members, online.self_id, _now_ms())
	if said != "" and notices != null: notices.show_toast(said, ToastLayer.Severity.INFO, "", NOTICE_S)

## How many are in the room, the player included (0 while not joined).
func people_count() -> int: return RoomOnline.people_count(online)

func _show_people() -> void:
	if pill != null: pill.set_count(people_count())

## The visitor's pill left of the place chip, `PILL_GAP` apart, its middle on the chip's.
func place_pill(chip: Control) -> void:
	if pill == null or chip == null: return
	var size := pill.get_combined_minimum_size()
	pill.size = size
	var chip_box := Rect2(chip.position, chip.size)
	pill.position = Vector2(chip_box.position.x - PILL_GAP - size.x, chip_box.position.y + (chip_box.size.y - size.y) * 0.5)

## The pill's drawer (`<owner>'s farm`).
func open_people() -> void:
	if safety != null: safety.call("open_people")

## A tap at a screen point: true when the name card took it (on another player's figure, or off an open card).
func pick(screen: Vector2) -> bool:
	return safety != null and bool(safety.call("pick", screen))

## Android Back: closes the name card or the drawer it opened; false when none was open.
func back() -> bool:
	return safety != null and bool(safety.call("back"))

## Anything open (the name card, the people drawer, a confirm or reason drawer): the farm leaves its own taps alone.
func is_open() -> bool:
	return safety != null and bool(safety.call("is_open"))

## A page over the farm (the profile), the app in the background or the farm going away: the card and its drawers close,
## nothing kept.
func close() -> void:
	if safety != null: safety.call("close")
	if emotes != null: emotes.close()
	if chat != null: chat.end_typing()   # C-828: the words stay till the farm is left (stop)

## The farm put aside (a page pushed over it: the cottage): out of the room until it comes back, as the pier does.
func hold() -> void:
	close()
	if online != null: online.hold()

func release() -> void:
	if online != null: online.release()

func stop() -> void:
	close()
	if chat != null: chat.close()   # C-828: leaving: the lines and the words typed go
	if online != null: online.stop()

func _on_failed(code: String) -> void:
	if code == Visit.FULL or code == Visit.UNAVAILABLE: _end(Visit.refusal_line(code, owner_name))

func _end(line: String) -> void:
	if _ended: return
	_ended = true
	stop()
	ended.emit(line)

func _now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED: close()
