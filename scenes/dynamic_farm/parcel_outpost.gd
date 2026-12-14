extends "res://scenes/p0/p0_outpost.gd"
## The dynamic farm's one 3D space (C-115; the owner on C-103#17: "在旧金山放一个固定3D空间入口,形式与交互都参考
## farm-dev"): farm-dev's Travel Post room (its post_office kit, post anchors, door, camera and walking;
## P0Outpost read only) with Jasmine (Market) behind the counter and Scott (Carpenter) where Sam stands. It opens from
## the map's Washington Square pin (town_entry.gd) and runs without the P0 runtime (use_runtime = false): no P0Runtime,
## P0Ui, session, online room or voice. It drives the room itself: the scene touchpad (GestureArbiter, as P0Ui's), the
## world prompts (names only, one open at a time, LOCK-07 v2) and p0_frame.
## Tapping Jasmine or her counter walks to the counter and opens her greeting, Sell her counter (LOCK-16); tapping Scott
## walks to him and opens his greeting (C-59's parcel_town.gd: the same lines, keys, save and commands). The door, or
## Back, returns to the map. Trades go through the player's own parcel save (`store`), as from the map before.
## C-191: the kit's board on the left wall (farm-dev's Fare Board, use_fee_board) is the Request Board: a facility
## (LOCK-07 v2: its icon button and `Request Board` strip, no badge), tapping it walks there and opens the board drawer
## (parcel_board.gd, through parcel_town.gd) with no greeting.
## Lock scope (C-115#9): LOCK-07 and LOCK-16 apply as on the main farm; Scott is no resident (no dialogue bar,
## LOCK-18) and the room holds two roles (LOCK-19 is for the main farm's outposts). C-191 (SEN-C-191#6): the board's
## rows are P0's UiBoardCard (E-11) with the gap on the key (LOCK-10); Jasmine's greeting and counter are unchanged.
## C-328 (SEN-C-305 §2.2): the room is shared. Signed in (the map's ApiClient with a token), it joins the dynamic farm's
## room `df-post:washington_square` (C-326, `/v1/parcels/online`, Bearer token): other players walk, sit and wear their
## outfits here through P0Online and OnlineCrowd (the nearest 8 full rigs, the rest simple), their account name over
## the head. The room's seats are the server's (dynamic_farm.json `online`): the packing stool (`seat_stool_1`), one
## player each, with its i-seat prompt (LOCK-07 v2) while it is free and the player stands. The people pill (LOCK-30,
## SEN-Q-492 R2) sits left of the place chip on the same row while the room is joined: how many are in this layer,
## the player included. Its drawer and the name card (R1 / R5, Block and Report) are SEN-C-330's; the emote ring (R4)
## comes with the emotes. Jasmine, Scott and the board still trade through the player's own parcel save. No account
## (the device stand-in, a local package): the room is the player's alone, as before. The connection, the pill and the
## name tags are parcel_room_online.gd's, shared with the pier (SEN-C-329). For SEN-C-330: `online` (P0Online: members,
## self_id, room, roster_changed) and `crowd` (OnlineCrowd: actors[id].position) are this room's; `people_pressed` is
## the pill's tap; `safety` (pick(screen) -> bool, close()) gets a scene tap first and is closed when the room is left.
## C-394: the fixed emotes (parcel_emotes.gd, SEN-C-327 图 3 3A, SEN-Q-492 R4): a tap on the player's own figure while
## they stand (not walking, not seated, no greeting up) opens the ring of four over the head; a key puts its bubble over
## the head for 2 s (Wave its clip, the others a hop) and tells the room, whose other players show it over this player's
## name. No HUD key is added; alone (no account) only the player sees it.
## C-530 (SEN-Q-835 R5; SEN-C-515 D-1388 图 4): the room channel's chat bar over the bottom left (parcel_room_chat.gd), as
## at the pier: the latest lines over a `Message` pill that opens the channel drawer (`Washington Square · Layer n`) in
## the safety layer's stack; a line said rises over its speaker's head. With the room only, and only for a player the age
## page lets through.
## C-828 (SEN-C-826, the owner's SEN-Q-1329): the bar is the bottom chat dock (the public screen over the input pill and
## the mic key; typing straight in over the keyboard, no drawer), the same as the pier's and the farms'; the scene row
## keeps the team pill alone while the dock holds the mic key.

signal people_pressed

const Town := preload("res://scenes/dynamic_farm/parcel_town.gd")
const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")
const Entry := preload("res://scenes/dynamic_farm/town_entry.gd")
const RoomSafety := preload("res://scenes/dynamic_farm/room_safety.gd")
## SEN-C-542: the voice team's pill and mic key on the scene's own layer (SEN-Q-871 V2).
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const Emotes := preload("res://modules/dynamic_farm/parcel_emotes.gd")
const RoomChat := preload("res://modules/dynamic_farm/parcel_room_chat.gd")
const ParcelCoins := preload("res://modules/dynamic_farm/parcel_coins.gd")
const PhoneKey := preload("res://scenes/dynamic_farm/phone_key.gd")
const SpawnSpread := preload("res://modules/dynamic_farm/parcel_spawn_spread.gd")
## farm-dev's Union Square Travel Post (assets/p0/p0_outposts.json): its kit and anchors. The room's name (its top
## bar) is the map pin's: Washington Square Travel Post since C-115#30.
const OUTPOST_ID := "sh_post_1"
## Who stands at which npc_ anchor, by parcel_town role.
const CAST := {"npc_keeper": Town.MARKET, "npc_sam": Town.CARPENTER}
## C-191: the board's anchor and its strip's name.
const BOARD_ANCHOR := "use_fee_board"
const BOARD_NAME := "Request Board"
## The anchors a tap may take: the keeper and the counter (one, LOCK-16), Scott, the Request Board (C-191: the kit's
## Fare Board), the door. The kit's Stamp Desk is the main farm's passport and stays scenery here.
const TAPPABLE := ["npc_keeper", "use_counter", "npc_sam", BOARD_ANCHOR, "exit"]
## The top bar's second line: the city (farm-dev's chip reads `San Francisco · <place>`).
const CITY := "San Francisco"
## C-328: the dynamic farm's room for this space (C-326; assets/farm/data/dynamic_farm.json `online.rooms`).
const ROOM_ID := "df-post:washington_square"
const RULES_PATH := "res://assets/farm/data/dynamic_farm.json"
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")
## The room's own seats on the kit (the packing stool), added to the kit's anchors here: P0's Travel Posts share
## post.anchors.json and list no seats, so the stool is a seat only in this room.
const SEAT_ANCHORS := "res://assets/dynamic_farm/washington_square/seats.anchors.json"
## SEN-C-330: the place in the people drawer's title, `Washington Square · Layer 1` (C-327#33; C-330#29).
const ROOM_PLACE := "Washington Square"
## The people pill sits this far left of the place chip (D-819 1A / 1C).
const PILL_GAP := 8

## store answers read() / send() for the player's parcel (parcel_farm_remote_store.gd or the local stand-in).
var store: RefCounted
var parcel_id := ""
var met_path := Town.MET_PATH
## C-328: the signed-in ApiClient the room joins with (its base_url and token); null or no token: no room.
var online_client: ApiClient
## SEN-C-330's safety layer (Block / Report): pick(screen: Vector2) -> bool takes a scene tap first (the name card on
## another player); close() when the room is left. The room's own (room_safety.gd) once it is joined; null before.
var safety: Object
## The parcel save the last greeting saw ({} before one opened): the map reads its own on return.
var farm := {}
var town: Control

var _hud: CanvasLayer
var _hud_root: Control
var _pad: Control
var _markers_root: Control
var _town_root: Control
var _top: HBoxContainer
var _voice_row: Control   # SEN-C-542
var _tags := {}       # anchor name → UiNpcNameTag
var _icons := {}      # anchor name → UiWorldIconButton
var _bars := {}       # anchor name → UiWorldNameBar
var _pending_pop := false
var _people: RoomOnline.PeoplePill   # the people pill (C-328)
var _player_tags: RoomOnline.NameTags
## C-394: the emote ring and bubbles, over the other players' names.
var emotes: Emotes.Layer
## C-530: the room channel's chat bar and the bubbles over heads (parcel_room_chat.gd).
var chat: RoomChat
## C-604: a computer's keyboard (an Android emulator's): the keys walk and open the chat.
var keys: PlayKeys
var _toasts: ToastLayer
## SEN-C-623 (design SEN-C-622 图 3, owner SEN-Q-971, LOCK-06): the farm's coins capsule under the top bar at the right,
## following the save's replies (parcel_coins.gd): a sale or a buy at the counter shows at once. Null where the room
## shows none (shows_coins).
var coins: ParcelCoins.Capsule
## SEN-C-598 (D-1630 frame 5): the farm's phone button at the right, at the farm's height, on the home's save the map
## handed in (PhoneKey.ARG) and then each greeting's; under the greetings and the room's layers. Not in the pizzeria
## (`with_phone` off): the owner's answer on SEN-C-591#4 left it out. SEN-C-656: under the safety layer's drawers, cards
## and the chat's terms card too, as the pier's.
var phone_key: Control
var phone_arg := {}
var with_phone := true
## C-731: how the places round the door's spawn a newcomer may be stood on are spread (spacing, reach; its defaults).
var spawn_spread := SpawnSpread.Settings.new()
## C-731: the player stays on the server's place only while still this near where they came in (m).
const SPREAD_STILL_M := 0.3
var _spread_pending := false   # the visit's places went with the join; its first `joined` places the player

func setup(args: Dictionary) -> void:
	use_runtime = false
	phone_arg = args.get(PhoneKey.ARG, {})
	super.setup({"outpost_id": OUTPOST_ID})
	outpost = outpost.duplicate(true)
	outpost["name"] = Entry.TITLE
	place_name = Entry.TITLE
	outpost["residents"] = []   # nobody else of the main farm's cast (Sigrid, Pip, Sam) stands here
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	met_path = str(args.get("met_path", Town.MET_PATH))
	outpost["seats"] = room_seats()   # the server's seats for this room (C-328): the packing stool
	var client = args.get("client", store.get("client") if store != null and "client" in store else null)
	online_client = client as ApiClient if client is ApiClient else null

## The seats of this room in the shared room table (dynamic_farm.json `online.rooms`, which the server reads too).
static func room_seats() -> Array:
	var rules := RulesSource.raw()   # C-750: the rules in use (the server's when it sent them)
	var rooms = rules.get("online", {}).get("rooms", []) if rules.get("online") is Dictionary else []
	for r in rooms:
		if r is Dictionary and str(r.get("id", "")) == ROOM_ID and r.get("seats") is Array: return (r.seats as Array).duplicate()
	return []

## The room's own seats file (SEAT_ANCHORS; C-438: the pizzeria has none, "").
func seat_anchors() -> String: return SEAT_ANCHORS

## The kit's anchors, then this room's seats (seat_anchors()) beside them.
func _build_anchors() -> void:
	super._build_anchors()
	var holder := room.get_node("Anchors") as Node3D
	for a in P0RoomAnchors.read_json(seat_anchors()).get("anchors", []):
		var m := Marker3D.new()
		m.name = str(a.name)
		m.position = P0RoomAnchors.vec(a.get("position"))
		if a.has("yaw_degrees"): m.rotation.y = deg_to_rad(float(a.yaw_degrees))
		holder.add_child(m)
		_anchors[str(a.name)] = m
		_data[str(a.name)] = a
	refresh_modules()

## P0 and North Beach both reuse this kit or its shell. Only the Travel Post
## scene opts in. Leave glass, emissive lamps and the shared plant atlas intact.
func _build_lights() -> void:
	super._build_lights()
	if not has_meta(&"avatar_finish"): return
	environment.ambient_light_color = Color("c4e5ed")
	environment.ambient_light_energy = 0.48
	var sun := room.get_node("RoomSun") as DirectionalLight3D
	sun.light_color = Color("fff4e0")
	sun.light_energy = 0.90
	var finishes := {}
	for piece: MeshInstance3D in art.find_children("*", "MeshInstance3D", true, false):
		if piece.mesh == null: continue
		for i in piece.mesh.get_surface_count():
			var src := piece.get_active_material(i) as StandardMaterial3D
			if src == null or src.albedo_texture == null or src.emission_enabled \
					or src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED: continue
			if not finishes.has(src):
				var mat := ShaderMaterial.new()
				mat.shader = preload("res://modules/dynamic_farm/post_paint.gdshader")
				mat.set_shader_parameter("atlas", src.albedo_texture)
				mat.set_shader_parameter("tint", src.albedo_color)
				mat.set_shader_parameter("leaves", src.resource_name == "SharedBotanicalAtlas")
				finishes[src] = mat
			if piece.material_override != null: piece.material_override = finishes[src]
			else: piece.set_surface_override_material(i, finishes[src])

func _room_ready() -> void:
	super._room_ready()
	_build_hud()
	if RoomOnline.can_join(online_client): go_online(online_client)

# ---------------------------------------------------------------- the shared room (C-328)
## Joins this room's layer on the dynamic farm's server as the signed-in player (the token is the identity, C-326):
## P0Online as the P0 rooms use it, only the Bearer handshake and the address differ. Reconnects as P0's do (1 / 2 / 5 s;
## the server puts a player back in the layer left within 60 s); a token the server no longer takes (4003) stops it.
## C-731: the visit's first join names the door's spawn and the places round it (spawn_places); the server stands the
## player on the first free one and `joined` says where (_on_joined puts the player there).
func go_online(client: ApiClient) -> void:
	attach_room(RoomOnline.connection(client))
	var door := anchor_data("spawn")
	var at := P0RoomAnchors.vec(door.get("position", [0, 0, 0]))
	online.spawns = spawn_places(at)
	_spread_pending = online.spawns.size() > 1
	online.start(ROOM_ID, Vector2(at.x, at.z))

## C-731 (SEN-C-532#89 B): the places a newcomer may stand in this layer, in order, room metres x / z: `at` (the door's
## spawn) first, then parcel_spawn_spread.gd's places round it on the floor the door reaches, spread as `spawn_spread`
## says and as the room's camera sees the floor, clear of the keepers and the seat.
func spawn_places(at: Vector3) -> Array[Vector2]:
	var origin := room.position if room != null else Vector3.ZERO
	var spawn := at + origin
	var door := anchor("exit")
	if bp == null or door == null: return [Vector2(at.x, at.z)]
	var avoid: Array = []
	for n in _anchors.keys():
		var a := anchor(str(n))
		if a != null and (str(n).begins_with("npc_") or str(n).begins_with("seat_")): avoid.append(a.global_position)
	var ax := SpawnSpread.axes(_cam_dir)   # the room's camera direction (the camera itself is framed later)
	var pool := SpawnSpread.candidates(bp, spawn, door.global_position, avoid, spawn_spread)
	var out: Array[Vector2] = []
	for p in SpawnSpread.places(spawn, pool, ax[0], ax[1], spawn_spread):
		out.append(p - Vector2(origin.x, origin.z))
	return out

## C-731: the first `joined` of the visit stands the player where the server put them (`spawn`, room metres) while they
## still stand where they came in (not walked off, not seated or walking somewhere); later ones change nothing here.
func _on_joined(info: Dictionary) -> void:
	super._on_joined(info)
	if not _spread_pending: return
	_spread_pending = false
	var placed = info.get("spawn")
	if not (placed is Array) or (placed as Array).size() != 2: return
	if seat != "" or not _walk.is_empty() or actor.state == "move" or actor.mover.is_moving(): return
	var start := reachable(anchor("spawn").global_position) if anchor("spawn") != null else actor.position
	if Vector2(actor.position.x - start.x, actor.position.z - start.z).length() > SPREAD_STILL_M: return
	var origin := room.position if room != null else Vector3.ZERO
	var to := Vector3(float(placed[0]) + origin.x, actor.position.y, float(placed[1]) + origin.z)
	if Vector2(to.x - actor.position.x, to.z - actor.position.z).length() < 0.01: return
	var facing := actor.facing()
	actor.teleport(to)
	actor.face(to + facing)

## The connection drives the crowd, the seats and the people pill (tests hand in one with a fake transport).
func attach_room(o: P0Online) -> void:
	attach_online(o)
	o.joined.connect(func(_i): _show_people())
	o.roster_changed.connect(_show_people)
	o.connection_changed.connect(func(_c): _show_people.call_deferred())   # said before the connection clears its roster
	if emotes != null: emotes.attach(o)
	_attach_safety(o)
	_attach_chat(o)

## SEN-C-330: Block and Report over this room (room_safety.gd): the pill opens its people drawer, a tap on another
## player's figure its name card (tap_scene asks it first), Android Back closes its top layer, leaving closes it all.
func _attach_safety(o: P0Online) -> void:
	if _hud_root == null or safety != null: return
	var s: Control = RoomSafety.new()
	_hud_root.add_child(s)   # over the touchpad, the prompts and the top bar
	s.safe_bottom = _safe_bottom()
	s.place_toast(safety_toast_top(), [_top] + ([_voice_row.call("toast_below")] if _voice_row != null else []))   # C-410; SEN-C-542 (3C)
	s.tags = _player_tags   # C-565: the name card's tail over the name tag
	s.setup(o, SafetyApi.new(online_client), ROOM_PLACE)
	safety = s
	people_pressed.connect(_open_people)

## C-410 (D-819 figure 2, README §2): the top edge of Block / Report's toast pill (`Blocked Leo`, `Report sent`…), 12
## under the top bar (back, people pill, place chip), as the farm's under its HUD; it stays under the bar if that grows.
func safety_toast_top() -> float:
	return _top.offset_top + _top.get_combined_minimum_size().y + UiTokens.SPACE_S5

## C-530: the chat bar on this room, its drawer in the safety layer's stack, up to under the top bar with the keyboard up.
func _attach_chat(o: P0Online) -> void:
	if chat == null or safety == null: return
	chat.safe_bottom = _safe_bottom()
	chat.top_limit = safety_toast_top()
	chat.attach(o, safety, ROOM_PLACE, online_client)

func _open_people() -> void:
	if safety != null and safety.has_method("open_people") and not is_instance_valid(town): safety.call("open_people")

## How many are in this layer, the player included (q(289)); the pill only while joined (D-819: hidden while it
## reconnects, the room goes on alone).
func people_count() -> int: return RoomOnline.people_count(online)

func _show_people() -> void:
	if _people != null: _people.set_count(people_count())

## The layer notice and a taken seat (P0Outpost's), on the room's own toast layer: over the room, at the foot of the
## screen as P0's with no quick bar.
func room_toast(text: String, _break_at_dot := false) -> void:
	if _toasts == null: return
	_toasts.anchor_bottom(_view().y - UiTokens.SIZE_QUICK_BAR_BOTTOM - _safe_bottom())
	_toasts.show_toast(text, ToastLayer.Severity.INFO)

func _safe_bottom() -> float:
	return RoomOnline.safe_bottom(_view().y)

func _process(dt: float) -> void:
	p0_frame({}, dt)

# ---------------------------------------------------------------- cast
## Jasmine and Scott at their anchors, built as P0Outpost builds its keepers (merged rig, idle, the room's long
## activity distances), in their C-59 looks; the name rides over the head as the kit's NpcNameTag (_markers_frame).
func _spawn_npcs() -> void:
	for n in CAST:
		var spot := anchor(n)
		if spot == null: continue
		var data := Town.npc(str(CAST[n]))
		var root := Node3D.new()
		root.name = "Npc_" + str(data.name)
		spot.add_child(root)
		var rig := Avatar.create_rig()
		rig.assembler = AvatarAssemblerMerged.new()
		rig.rotation.y = PI   # the rig faces +Z; the anchor's yaw is where the NPC faces
		for child in rig.get_children():
			if child is RigActivity:
				child.reduced_distance = 50
				child.sleep_distance = 80
		root.add_child(rig)
		rig.config_applied.connect(func(_c): rig.play_motion("idle"))
		rig.apply_config(OnlineAppearance.config({"version": 1, "slots": data.slots}, true))
		npcs[n] = {"id": str(CAST[n]), "name": str(data.name), "root": root}

func _tappable() -> PackedStringArray:
	var out := PackedStringArray()
	for n in super._tappable():
		if TAPPABLE.has(n) or _lone_seats().has(n): out.append(n)   # C-328: the stool, the room's seat
	return out

## Names only (LOCK-07 v2, q(62)): Jasmine and Scott their names over their heads, the door i-door + Map.
func _marker(n: String, _view: Dictionary) -> Dictionary:
	if npcs.has(n):
		return {kind = "npc", name = str(npcs[n].name), head = (npcs[n].root as Node3D).to_global(NAME_OVER_HEAD),
			talking = is_instance_valid(town) and town.who == str(npcs[n].id)}
	if n == "exit": return {kind = "facility", icon = load("res://assets/p0/icons/door.svg"), name = exit_to}
	if n == BOARD_ANCHOR: return {kind = "facility", icon = P0Logic.icon("board"), name = BOARD_NAME}
	if _lone_seats().has(n): return super._marker(n, _view)   # i-seat while free and the player stands (C-328)
	return {}

func _on_facility(n: String) -> void:
	if n == "npc_keeper" or n == "use_counter": open_town(Town.MARKET)
	elif n == BOARD_ANCHOR: open_town(Town.BOARD)
	elif npcs.has(n): open_town(str(npcs[n].id))
	elif n.begins_with("seat_"): _claim(n)   # C-328: the server holds the seat (alone: it is ours)

# ---------------------------------------------------------------- the keepers' greetings (C-59 parcel_town.gd)
## Opens `who`'s greeting over the room; the room stands still under it and the prompts step aside.
func open_town(who: String) -> void:
	if is_instance_valid(town) or _leaving or store == null or seat != "": return
	if emotes != null: emotes.close_ring()
	p0_joystick(Vector2.ZERO)
	(_pad.get("arb") as GestureArbiter).reset()
	town = Town.open(_town_root, who, store, parcel_id, met_path)
	town.closed.connect(_town_closed.bind(town))

func _town_closed(t: Control) -> void:
	if not t.farm.is_empty():
		farm = t.farm.duplicate(true)
		if phone_key != null and t.has_method("server_now"): phone_key.show_save(parcel_id, farm, t.server_now())
	if town == t: town = null

# ---------------------------------------------------------------- leaving
## The door, Back or the top bar's back: the room pops itself and the map comes back (AppRouter).
func leave() -> void:
	if _leaving: return
	if chat != null: chat.close()
	_close_safety()
	if emotes != null: emotes.close()
	super.leave()
	if not _pending_pop:
		_pending_pop = true
		_pop.call_deferred()

## The room is gone however it went (the door, Back, the map taking over): SEN-C-330's layer closes once.
func _exit_tree() -> void:
	if chat != null: chat.close()
	_close_safety()
	super._exit_tree()

func _close_safety() -> void:
	var s := safety
	safety = null
	if s != null: s.call("close")

func _pop() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.top_instance() == self: router.pop_instance()

## C-604: whether the keyboard reaches the room (the walk, Enter's chat): not leaving, no greeting or counter open, no
## layer of the room's (a drawer, a card), no phone over the room (SEN-C-643: its scrim stops a finger).
func keys_reach_room() -> bool:
	if phone_key != null and phone_key.phone_open(): return false
	return not _leaving and not is_instance_valid(town) and not (safety != null and bool(safety.call(&"is_open")))

## Android Back: an open greeting or counter closes a layer first (as on the map); otherwise farm-dev's rule, the
## player walks out through the door.
func is_back_navigation_locked() -> bool:
	if _voice_row != null and bool(_voice_row.call("back")): return true   # SEN-C-542: its Friends page or card first
	if phone_key != null and phone_key.close_phone(): return true   # SEN-C-598: the phone first, as on the farm
	if safety != null and safety.has_method("back") and bool(safety.call("back")): return true   # SEN-C-330's layers
	if emotes != null and emotes.ring_open:   # C-394: the emote ring folds first
		emotes.close_ring()
		return true
	if is_instance_valid(town):
		if not town.step_back(): town.close()
		return true
	return super.is_back_navigation_locked()

func suspend() -> void:
	super.suspend()
	if _hud: _hud.hide()
	if emotes != null: emotes.close()
	if chat != null: chat.close()

func resume() -> void:
	super.resume()
	if _hud: _hud.show()

# ---------------------------------------------------------------- HUD: touchpad, prompts, top bar
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "RoomHud"
	_hud.layer = 20
	add_child(_hud)
	var root := Control.new()
	root.theme = UiKit.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)
	_hud_root = root
	_pad = TouchPad.new()
	_pad.name = "TouchPad"
	_pad.set("room", self)
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_pad)
	keys = PlayKeys.new()
	keys.name = "PlayKeys"
	keys.world = keys_reach_room
	keys.moved.connect(p0_joystick)
	keys.chat.connect(func(): if chat != null and keys_reach_room(): chat.open_typing())
	add_child(keys)
	_markers_root = Control.new()
	_markers_root.name = "Prompts"
	_markers_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_markers_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_markers_root)
	# C-329 (C-328's V-1257): the other players' names over the world prompts, so the door's `Map` strip does not cover a
	# name when both stand at the door; under the top bar, the greetings and the toasts. C-731: a tap on a name opens that
	# player's name card (room_safety.gd pick, before the prompts), never the prompt under it.
	_player_tags = RoomOnline.NameTags.new()
	root.add_child(_player_tags)
	# C-394: the emote bubbles and ring over the names (the ring over every name and bubble), under the bar and greetings.
	emotes = Emotes.Layer.new()
	emotes.tags = _player_tags
	emotes.crowd = crowd
	emotes.self_rig = actor.rig if actor != null else null
	emotes.emoted.connect(_on_emote)
	root.add_child(emotes)
	# C-530: the chat bar and the line bubbles, over the names and emotes, under the bar, greetings and safety layer.
	chat = RoomChat.new()
	chat.tags = _player_tags
	chat.emotes = emotes
	chat.team = VoiceTeam.service()   # C-828: the dock's mic key
	root.add_child(chat)
	_top = _top_bar()
	root.add_child(_top)
	if shows_coins():
		coins = ParcelCoins.Capsule.new(true)
		root.add_child(coins)
		coins.hang_under(_top)
		_read_coins()
	# SEN-C-542 (SEN-Q-871 V2, LOCK-06 kept): in a team, the team pill and mic key under the top bar at the right (under
	# SEN-C-623's coins capsule while it shows), on the scene's layer; the pill opens the Friends page over the room.
	_voice_row = VoiceUi.SceneRow.new(VoiceTeam.service(), _top, [coins])
	_voice_row.connect(&"team_pressed", func(): _voice_row.call("open_team"))
	_voice_row.set("key_in_dock", func() -> bool: return chat != null and chat.has_mic())   # C-828: the mic key in the dock
	root.add_child(_voice_row)
	if with_phone:
		phone_key = PhoneKey.new()
		root.add_child(phone_key)
		phone_key.place_tip(safety_toast_top(), [_top, coins, _voice_row.call("toast_below")])   # SEN-C-661 coins (null where none); SEN-C-542 (3C) team row
		phone_key.show_arg(phone_arg)
	_town_root = Control.new()
	_town_root.name = "Keepers"
	_town_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_town_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_town_root)
	_toasts = ToastLayer.new()
	_toasts.name = "Toasts"
	_toasts.theme = UiKit.theme()
	root.add_child(_toasts)
	if crowd != null: crowd.download_failed.connect(_download_failed)

## SEN-C-623: the Travel Post shows the coins capsule (the six spaces of SEN-Q-971; the pizzeria, built on this room,
## does not).
func shows_coins() -> bool: return true

## SEN-C-623: the save read once on the way in (a GET; no gift), so the capsule shows the server's coins before the first
## greeting reads it. The store hands the reply to the capsule (parcel_coins.gd); a failed read leaves what it showed.
func _read_coins() -> void:
	if store == null or not store.has_method("read"): return
	await store.read()

## SEN-C-427: a part another player wears could not be downloaded (OnlineCrowd.download_failed); they keep its slot's
## default part and the player stays where they are.
func _download_failed(text: String) -> void:
	if _toasts == null: return
	_toasts.anchor_bottom(_view().y - UiTokens.SIZE_QUICK_BAR_BOTTOM - _safe_bottom())
	_toasts.show_toast(text, ToastLayer.Severity.REFUSED)

## The dynamic farm's top bar (as on the parcel, C-74; C-186 / C-185 §3.3A: the farm's v3 glass): a Ø36 glass back in
## its 44 hit area and a glass capsule with the place's name over the city, at the HUD's place. SEN-C-623: the coins
## capsule hangs under it at the right (_build_hud).
func _top_bar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.name = "TopBar"
	bar.theme = UiKit.theme()
	bar.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = UiTokens.SIZE_SCREEN_EDGE - (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	bar.offset_right = -UiTokens.SIZE_SCREEN_EDGE
	bar.offset_top = UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := UiGlassButton.new(null, UiGlassButton.Glyph.BACK)
	back.name = "Back"
	back.tooltip_text = "Back"
	back.pressed.connect(func(): if not is_instance_valid(town): leave())
	bar.add_child(back)
	var chip := UiGlassCapsule.new()
	chip.name = "Place"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.text = place_name
	chip.detail = CITY
	var title := chip.label()
	title.name = "Title"
	title.theme_type_variation = UiTokens.STYLE_TYPE_LABEL_ON_DARK
	chip.detail_label().name = "City"
	# Two lines trim with … by default, which leaves a label no width of its own: the room's two short lines show whole.
	title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	chip.detail_label().text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	# C-328 (LOCK-30, SEN-Q-492 R2): the people pill left of the chip on its row, 8 apart; shown while the room is joined.
	var row := HBoxContainer.new()
	row.name = "PlaceRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_theme_constant_override(&"separation", PILL_GAP)
	row.add_child(_people_pill())
	row.add_child(chip)
	bar.add_child(row)
	return bar

## The people pill (parcel_room_online.gd): its tap is people_pressed (SEN-C-330's drawer).
func _people_pill() -> Control:
	_people = RoomOnline.PeoplePill.new()
	_people.pressed.connect(func(): people_pressed.emit())
	return _people

func _room_frame(view: Dictionary, dt: float) -> void:
	super._room_frame(view, dt)
	# under a greeting, as the prompts; SEN-C-656: under the room's layers (the chat's terms card and drawer), as the pier's
	if phone_key != null: phone_key.visible = not is_instance_valid(town) and not (safety != null and bool(safety.call(&"is_open")))
	if _markers_root != null: _markers_frame()
	if _player_tags != null: _player_tags.step(crowd, cam, _crowd_height, is_instance_valid(town))
	if emotes != null:
		if emotes.ring_open and not can_emote(): emotes.close_ring()
		emotes.visible = not is_instance_valid(town)   # under a greeting, as the names
		emotes.step(dt, Emotes.head_of(actor.screen_box(cam)))
	if chat != null:
		chat.visible = not is_instance_valid(town)   # under a greeting, as the names
		chat.self_head = Emotes.head_of(actor.screen_box(cam))

## The other players' names over their heads (parcel_room_online.gd NameTags); down under a greeting, as the prompts.
func player_tag(id: int) -> Control: return _player_tags.tag(id) if _player_tags != null else null

## The world prompts as P0Ui draws them for a room (P0Room._markers): an NPC's name over the head, highlighted while it
## is the one in reach; the door's i-door button, opened into its `Map` strip while it is the one in reach. While a
## greeting is up none show (P0Ui hides markers under a modal).
func _markers_frame() -> void:
	var marks := {}
	if not is_instance_valid(town):
		for n in _tappable():
			var m := _marker(n, {})
			if not m.is_empty(): marks[n] = m
	var open := card_pick(marks) if not marks.is_empty() else ""
	var area := Rect2(Vector2.ZERO, _view())
	for n in marks:
		var m: Dictionary = marks[n]
		if str(m.kind) == "npc":
			var tag: UiNpcNameTag = _tags.get(n)
			if tag == null:
				tag = UiNpcNameTag.new()
				tag.name = "Tag_" + n
				_markers_root.add_child(tag)
				_tags[n] = tag
			var head := cam.unproject_position(m.head)
			tag.visible = area.has_point(head)
			tag.text = str(m.name)
			tag.highlight = n == open
			tag.place_over(head)
			continue
		var at := _prompt_point(n)
		var bar: UiWorldNameBar = _bars.get(n)
		var icon: UiWorldIconButton = _icons.get(n)
		if icon == null:
			icon = UiWorldIconButton.new()
			icon.name = "Icon_" + n
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_markers_root.add_child(icon)
			_icons[n] = icon
			bar = UiWorldNameBar.new()
			bar.name = "Strip_" + n
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.visible = false
			_markers_root.add_child(bar)
			_bars[n] = bar
		icon.icon = m.icon
		icon.place_at(at)
		var on := area.has_point(at)
		if n == open and on and str(m.kind) != "seat":   # a seat's i-seat goes Near, never a strip (P0Room._markers)
			bar.icon = m.icon
			bar.text = str(m.name)
			bar.anchor_at(at)
			if not bar.visible:
				bar.set_openness(0.0)
				bar.visible = true
				bar.expand()
			icon.visible = false
		else:
			bar.visible = false
			icon.visible = on
	for n in _tags: if not marks.has(n): (_tags[n] as Control).visible = false
	for n in _icons:
		if not marks.has(n):
			(_icons[n] as Control).visible = false
			(_bars[n] as Control).visible = false

## Where a facility's prompt sits on screen: its badge_ point (the door's over the threshold), else over its anchor.
func _prompt_point(n: String) -> Vector2:
	var obj := P0RoomAnchors.object_of(n)
	var badge := anchor("badge_" + (obj if obj != "" else n))
	return cam.unproject_position(badge.global_position if badge else anchor(n).global_position + _hit_lift(n) * 1.1)

## The prompt under a screen point (a name tag or the door's button / strip), as P0Ui._tap_at reads them; "".
func prompt_at(screen: Vector2) -> String:
	for n in _bars: if (_bars[n] as Control).visible and (_bars[n] as UiWorldNameBar).hit_rect().has_point(screen): return n
	for n in _icons: if (_icons[n] as Control).visible and (_icons[n] as UiWorldIconButton).hit_rect().has_point(screen): return n
	for n in _tags: if (_tags[n] as Control).visible and (_tags[n] as UiNpcNameTag).hit_rect().has_point(screen): return n
	return ""

## C-394: a scene tap that was on the player's own figure (parcel_emotes.gd self_tap: down at `start`, up at `end`, held
## `held_ms`) while they may emote opens the ring over the head; true when it did (the tap goes nowhere else).
## C-731: not when the tap is on another player first (their name tag, or their figure in front of the player's own,
## room_safety.gd other_first): then tap_scene opens their name card.
func emote_tap(start: Vector2, end: Vector2, held_ms: int) -> bool:
	if not can_emote() or emotes.ring_open: return false
	var box := actor.screen_box(cam)
	if not Emotes.self_tap(box, start, end, held_ms): return false
	if safety != null and safety.has_method("other_first") \
			and bool(safety.call("other_first", end, cam.global_position.distance_to(actor.global_position))): return false
	emotes.open_ring(Emotes.head_of(box))
	return true

## Whether the ring may open (D-819 图 3: not walking, fishing or seated): standing, no greeting up, not getting up.
func can_emote() -> bool:
	if emotes == null or actor == null or _leaving or is_instance_valid(town): return false
	if seat != "" or not _standing.is_empty() or not _glide.is_empty() or not _sit_request.is_empty(): return false
	return actor.state != "move" and not actor.mover.is_moving()

## The player's own emote went (the ring's key): Wave plays the rig's clip (the others hop in the layer).
func _on_emote(kind: String) -> void:
	if kind == "wave": actor.gesture("emote_wave", OnlineCrowd.EMOTE_WAVE_S)

## A tap on the scene (P0Ui._tap_at for a room): a prompt walks to its own anchor; a double tap recenters; anything
## else is the room's own tap (P0Room.pick: the nearest facility to the point). Returns whether something was hit.
func tap_scene(screen: Vector2, double := false) -> bool:
	if is_instance_valid(town) or _leaving: return false
	if safety != null and bool(safety.call("pick", screen)): return true   # SEN-C-330: the name card took the tap
	var n := prompt_at(screen)
	if n == "": n = pick(screen)
	if n != "":
		if not _standing.is_empty(): return true   # getting up from the stool: the tap waits (P0Outpost.p0_tap)
		# C-328: a seat walks there if it is free; seated, the player gets up first (the stool's box holds no path)
		var go := func(): _go_sit(n) if _lone_seats().has(n) else walk_to(n)
		if seat != "": _stand_up(go)
		else: go.call()
		return true
	if double: p0_recenter()
	return false

## The scene band (P0Ui._TouchPad, read only): a press-and-drag is the floating joystick, a short tap picks, a double
## tap recenters, two fingers pinch; GestureArbiter keeps farm-dev's thresholds.
class TouchPad extends Control:
	var room: Node
	var arb := GestureArbiter.new(GestureArbiter.Mode.SCENE)
	func _ready() -> void: mouse_filter = Control.MOUSE_FILTER_STOP
	func _notification(what: int) -> void:
		if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
			var pinching := arb.is_pinching()
			arb.reset()
			queue_redraw()
			if room != null:
				room.p0_joystick(Vector2.ZERO)
				if pinching: room.p0_zoom_end()
	func _gui_input(e: InputEvent) -> void:
		if room == null: return
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			room.p0_zoom(0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1, get_global_transform_with_canvas() * e.position)
			room.p0_zoom_end()
			return
		for o in arb.feed(e, Time.get_ticks_msec()):
			match o.kind:
				&"joystick_move":
					room.p0_joystick(o.vector)
					queue_redraw()
				&"joystick_end":
					room.p0_joystick(Vector2.ZERO)
					queue_redraw()
				&"tap":
					var at: Vector2 = get_global_transform() * o.pos
					# C-394: a tap on the player's own figure opens the emote ring (walking or seated it does not); C-666: a room
					# without the ring (the cottage, C-398: no emotes indoors) sends every tap to tap_scene
					if room.has_method("emote_tap") and room.emote_tap(get_global_transform() * o.start, at, int(o.held)): arb.consume_tap()
					elif room.tap_scene(at, bool(o.double)): arb.consume_tap()
				&"pinch": room.p0_zoom(o.factor, get_global_transform_with_canvas() * o.center)
				&"pinch_end": room.p0_zoom_end()
	func _draw() -> void:
		var start := arb.origin()
		var now := arb.position()
		if not arb.is_steering() or now.distance_to(start) < GestureArbiter.TAP_SLOP: return
		var radius := arb.stick_radius
		draw_circle(start, radius, Color(1, 1, 1, 0.35))
		draw_arc(start, radius, 0, TAU, 48, Color(0.37, 0.66, 0.35, 0.7), 2.0)
		var k := start + ((now - start).limit_length(radius))
		draw_circle(k, radius * 0.45, Color(0.98, 0.97, 0.94, 0.95))
		draw_circle(k, radius * 0.3, Color(0.5, 0.78, 0.42))
