extends "res://scenes/dynamic_farm/parcel_outpost.gd"
## The North Beach Pizzeria (C-438; SEN-C-431): the dynamic farm's sixth outpost (LOCK-19 增补, the owner's Q-698),
## opened from its map pin (town_entry.gd pizzeria()) as the Washington Square room is. It is that room's way of being
## run without the P0 runtime (parcel_outpost.gd: the scene touchpad, the world prompts, the top bar with the place over
## the city, the door's i-door + `Map`, Back walking out, AppRouter popping it), on SEN-C-436's room instead of
## farm-dev's post kit: north_beach_pizzeria.tscn (the shell, counter, oven, prep bench and pantry, their colliders the
## walk grid reads, and the pizzaiolo standing on the staff step behind the counter). Its camera, sun and ambience are
## the art's signed view (north_beach_pizzeria_view.tscn), held in LAYOUT; the view is pitched to the rooms' 33° as
## every room is (P0Room.ROOM_PITCH_DEG) and framed on the keeper and the counter (frame_all).
## A tap on the pizzaiolo or the order counter walks to the order point in front of it and opens his greeting
## (pizzeria_greeting.gd; LOCK-16 增补 Q-698: the same NPC card, one primary key `Work`, no counter drawer). Work asks
## for the shift: `work_requested`, and WORK_SCENE (SEN-C-439's pizza_shift.tscn) over the room. SEN-C-774: the
## greeting's Short shift key opens the same page with `short` (its Open shop takes the short shift's Energy).
## Alone: the pizzeria has no room on the server yet (parcels/online.ts knows `df-pier` and `df-post` only), so no
## other players, people pill, Block / Report or seat; the player's own emotes stay as in the post's offline room.
## SEN-C-781 (C-748 final §13): the shop looks the recipe codex earned (a neon sign, patio seats, a stone oven, a menu
## board, the critic's award; no numbers on them) stand in the room as placeholders (LOOKS: simple shapes in their
## colours) until the art card draws them; read from the save on the way in and again when the shift page closes.
signal work_requested

const Greeting := preload("res://scenes/dynamic_farm/pizzeria_greeting.gd")
const ART := "res://scenes/north_beach_pizzeria/north_beach_pizzeria.tscn"
## The room's camera and light (from north_beach_pizzeria_view.tscn) and its anchors, in the art's metres.
const LAYOUT := "res://assets/dynamic_farm/north_beach_pizzeria/layout.json"
const ANCHORS := "res://assets/dynamic_farm/north_beach_pizzeria/pizzeria.anchors.json"
## The art's keeper (SEN-C-436's shopkeeper.tscn, already built from his look) stands for the npc_keeper anchor.
const KEEPER_NODE := "Shopkeeper"
## SEN-C-439's portrait page (pizza_shift.tscn): opened over the room by Work (store, parcel_id and client as the room has).
const WORK_SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
## The outpost's id here (P0Outpost.outpost; not a P0 outpost, no runtime reads it).
const PIZZERIA_ID := "df_north_beach_pizzeria"
const Shop := preload("res://modules/dynamic_farm/pizza_shop.gd")
## SEN-C-781: each shop look's placeholder in the art's metres: [shape, size, where, colour] (box or cylinder; a cylinder's
## size is radius, height, the patio's two seats side by side).
const LOOKS := {
	"neon_sign": ["box", Vector3(0.7, 0.16, 0.03), Vector3(-0.84, 1.75, -0.98), Color("FF5FA2")],
	"patio": ["cylinder", Vector3(0.16, 0.42, 0.0), Vector3(0.95, 0.21, 1.25), Color("4FA3D9")],
	"stone_oven": ["box", Vector3(0.5, 0.6, 0.45), Vector3(-1.3, 0.3, 1.3), Color("8C8378")],
	"menu_board": ["box", Vector3(0.36, 0.5, 0.04), Vector3(0.45, 0.55, 1.75), Color("2F3B33")],
	"critic_award": ["box", Vector3(0.22, 0.28, 0.02), Vector3(0.1, 1.45, -0.98), Color("E8B93A")],
}

func setup(args: Dictionary) -> void:
	use_runtime = false
	outpost = {"id": PIZZERIA_ID, "role": "pizzeria", "name": Entry.PIZZERIA.title, "keeper": {"role": Greeting.ROLE,
		"name": Greeting.NAME}, "residents": [], "seats": []}
	role = "pizzeria"
	keeper = outpost.keeper
	place_name = str(Entry.PIZZERIA.title)
	art_scene = load(ART)
	layout_path = LAYOUT
	anchors_path = ANCHORS
	backdrop = {}
	exit_to = "Map"
	with_phone = false   # SEN-C-598: no phone button here (SEN-C-591#4 kept the pizzeria out)
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	var client = args.get("client", store.get("client") if store != null and "client" in store else null)
	online_client = client as ApiClient if client is ApiClient else null

## No seats file of its own (the post's stool is not here).
func seat_anchors() -> String: return ""

func _room_ready() -> void:
	super._room_ready()
	show_looks()

## Back from the shift page (the router resumes the room): the looks a shift earned stand in it now.
func resume() -> void:
	super.resume()
	show_looks()

## SEN-C-781: the save read, the looks it has earned put in the room (those already there kept; none without a save).
func show_looks() -> void:
	if store == null or not store.has_method("read"): return
	var r: Dictionary = await store.read()
	if not is_inside_tree() or not r.get("farm") is Dictionary: return
	place_looks(Shop.looks_earned(Shop.rules(), r.farm))

## The placeholders for `earned` (look ids) under the art's `Looks` node; the others taken away.
func place_looks(earned: Array) -> void:
	if art == null: return
	var holder := art.get_node_or_null(^"Looks") as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = "Looks"
		art.add_child(holder)
	for c in holder.get_children():
		if not earned.has(str(c.name)): c.queue_free()
	for id in earned:
		if not LOOKS.has(id) or holder.has_node(NodePath(str(id))): continue
		var spec: Array = LOOKS[id]
		var node := Node3D.new()
		node.name = str(id)
		node.position = spec[2]
		holder.add_child(node)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = spec[3]
		if id == "neon_sign":
			mat.emission_enabled = true
			mat.emission = spec[3]
			mat.emission_energy_multiplier = 1.5
		for k in (2 if id == "patio" else 1):
			var mesh := MeshInstance3D.new()
			if spec[0] == "cylinder":
				var c := CylinderMesh.new()
				c.top_radius = spec[1].x
				c.bottom_radius = spec[1].x
				c.height = spec[1].y
				mesh.mesh = c
			else:
				var b := BoxMesh.new()
				b.size = spec[1]
				mesh.mesh = b
			mesh.material_override = mat
			mesh.position = Vector3(k * 0.45, 0, 0)
			node.add_child(mesh)

## SEN-C-623: no coins capsule here (SEN-Q-971 names six spaces; the pizzeria is not one of them).
func shows_coins() -> bool: return false

## The art's signed look: its ambience under Godot's linear tone mapping, with the art's background round the room, and
## no reflections off it (north_beach_pizzeria_view.tscn's Environment); P0Room's sun from the layout's review values.
func _build_environment() -> void:
	super._build_environment()
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED

## The room has no server room yet: alone, as the post is without an account.
func go_online(_client: ApiClient) -> void: pass

## The pizzaiolo is the art's own (shopkeeper.tscn, his look from outpost_npcs.json): he stands for the keeper.
func _spawn_npcs() -> void:
	var root := art.get_node_or_null(KEEPER_NODE) as Node3D
	if root == null or anchor("npc_keeper") == null: return
	npcs["npc_keeper"] = {"id": Greeting.WHO, "name": Greeting.NAME, "root": root}

## The pizzaiolo or his counter: the greeting (LOCK-16); the door is P0Room's.
func _on_facility(n: String) -> void:
	if n == "npc_keeper" or n == "use_counter": open_town(Greeting.WHO)

## His greeting over the room, as parcel_outpost opens Jasmine's (the room stands still under it, the prompts step aside).
func open_town(_who: String) -> void:
	if is_instance_valid(town) or _leaving or seat != "": return
	if emotes != null: emotes.close_ring()
	p0_joystick(Vector2.ZERO)
	(_pad.get("arb") as GestureArbiter).reset()
	town = Greeting.open(_town_root)
	town.closed.connect(_town_closed.bind(town))
	town.work_requested.connect(start_work)
	town.short_requested.connect(start_work.bind(true))

## Work: the shift starts (SEN-C-439's page over the room); Short shift (SEN-C-774): the same page, short.
func start_work(short := false) -> void:
	work_requested.emit()
	if not ResourceLoader.exists(WORK_SCENE): return
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.has_method("open_instance"):
		var args := {"store": store, "parcel_id": parcel_id, "client": online_client}
		if short: args.short = true
		router.open_instance(WORK_SCENE, args)
