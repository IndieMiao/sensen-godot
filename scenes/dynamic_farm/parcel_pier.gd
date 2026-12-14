extends Node3D
## The Aquatic Park pier (C-232, 0.4.7): the dynamic farm's second 3D space after the Washington Square room, opened from
## its map pin (town_entry.gd pier()). The model is SEN-C-233's (PIER_SCENE); this scene reads only its root's
## `Entrance` marker and four metadata contours, local x/z in metres (C-233#72): `walk_polygon` (where one walks),
## `stand_polygon` (the band along the edge one fishes from), `fish_edge` (the open line along it, from the inner curve
## round the belvedere to the outer one) and `water_polygon` (the water a line may land in). The whole edge fishes
## (the owner on SEN-C-233#50: no single fishing spot, a tap on the water casts): a tap on the water walks the player to
## the nearest point of `fish_edge` and casts toward the tap; a tap on the deck walks there; a drag is the floating
## joystick; two fingers pinch. The save holds only this player's line, no spot is held (C-329: the others at the pier are
## the room's, below).
## Fishing goes through the home's parcel save (store: read / send, as the room's keepers): ParcelFishingPanel and
## FishingPresentation (the P0 pond's pose, rod, line, float, landing arc), the walking camera's scale, pitch and yaw
## (LOCK-24 ①; panned to frame the cast since C-348). The first visit sends `visit_pier` (the Starter Rod, once); the
## bait chip picks the bait in the bag for the next cast. The top bar's back (or Android Back) returns to the map;
## beside the place, the farm's clay Energy capsule (LOCK-06, C-250) shows the save's Energy as one fishes.
## Without the model (a build before SEN-C-233 lands) a plain straight pier stands in, with the same four contours.
## C-261: a tap on the water while the save is still being read (C-256's tries, up to ~33 s when every one fails) walks the
## player to its edge point as before, and there the player waits for the read under the kit's pending spinner (UiSpinner,
## D-10, shown after MOTION_PENDING_DELAY_MS as F-08 has it) over their head; no words. The read that is under way is the
## one waited for (no second read); once it is in the line goes out once, else the pier's toast says it could not reach the
## farm. Another tap on the water from the same edge point re-aims the waiting cast; walking away (a tap on the deck, the
## joystick, a tap on water elsewhere) drops it and the spinner.
## C-297 (the owner on SEN-C-291, 3: run to the nearest fishing spot, any edge of the island near enough to the water, no
## fixed spot): a tap on the water is "fish". The player goes to the spot that
## fishes nearest to them — any walkable cell within the rules' `fishing.pier.reach_m` of the water (ParcelFishing
## fishable_spot, the server's own rule), scored by the walk to it plus `tap_weight` × its distance to the tap (the walk
## decides; the tap only picks the side when both are as near) — and casts toward the tap when the tap is in front of
## them, else straight out over the water. `cast_line` names that spot and the server checks it fishes (SPOT_FAR).
## Players may stand close together or on one spot (owner SEN-Q-465: no set gap). fish_edge is no longer what one
## stands on.
## C-341: `water_polygon` stops short of water one sees: in the default view, the bay in front of the island at the
## pier's foot (south of z 8.5) lies outside it, so a tap there cast nothing and the player stood still (the tap did meet
## the water; no spot was looked for). A tap on the water outside water_polygon whose ray meets none of the model's land
## or fittings on the way (the tap-only TapShore body, SHORE_LAYER) is on the bay all the same and goes to the same
## nearest spot by the same rule; the line still lands inside water_polygon (toward the tap when it lies in front, else
## straight out). Where one stands and how near fishes are C-297's, unchanged; a tap on land does nothing, as before.
## C-348 (the owner on SEN-Q-534, docs/plans/C-298.md 2.3; LOCK-01 / LOCK-24 reconsidered for the dynamic farm only): the
## camera while fishing. The walking camera's scale, pitch and yaw stay; it pans to frame the player and the float as the
## P0 pond does (fishing_focus). Until the reel, the scene takes gestures through the panel's input shield: one finger
## drags the view (no joystick: the player is locked), two pinch, a double tap frames again; the player or the float
## stays on the screen (a drag past that gives and springs back). The bite frames again when the float has left the band.
## The reel and its settling take no gestures (a thumb on the key; a stray finger dragging the view would lose the fish)
## and keep the float framed as it swings. Once the panel closes the view stays until the player walks (as P0's).
## C-841 (the owner on SEN-C-817#20, LOCK-24 reconsidered): no camera shake while fishing. The reel followed the float's
## swing (the fish's sideways pull, the bob), so the view shook with it; from the cast to the result it now frames where
## the line landed and holds still, with room for the float's swing (FishingPresentation.FX_SWAY_M) on the screen. The
## fight still reads on the float, the rod, the rings and the gauge, which all go on as before (fishing_focus).
## C-347 (the owner on SEN-Q-534; SEN-C-298 §2.2 steps 8–10, LOCK-24 back to P0's way): a settled cast stows the panel by
## itself (ParcelFishingPanel.stowed) and its line floats over the player's head (the farm's UiGainFloat: the catch's
## `Got Pond Crucian ×1` with the fish, or the failure line); the player walks free and a tap on the water casts again,
## by C-297's rule. A tap on the water within RECAST_GUARD_MS of the panel closing casts nothing (a tap meant for the
## key as it folded away).
## C-351 (the owner on SEN-Q-534 ③; SEN-C-298 §2.4): the presentation plays SEN-C-349's splash at the float (waiting and
## reeling rings; the bite, lift, breach and escape one-offs) with the game's own sounds (SPLASH_SOUNDS), and keeps the
## reel's gauge off the splash's rings. Rules, Energy, the catch and the server are as they were.
## C-329 (SEN-C-305 §2.1; the room service is C-326's, the client pieces C-328's parcel_room_online.gd): others at the
## pier. Signed in (the save's API client with a token), the pier joins its room `df-pier:aquatic_park` (12 a layer, a full
## one opens the next; P0's toast says so); no account, or the room out of reach: the pier is one player's, no window over
## it. The others walk (OnlineCrowd: eight animated rigs, simple figures past them) with their names over their heads (the
## shared NameTags, over the pier's world hints: the read's spinner and the catch's line), and their casts, bites, reels
## and catches show as P0's pond shows them, on the pier's float and ink line at its bay (OnlineCrowd.fishing_style). This
## player's line goes to the room as the panel moves (line_state); a catch stays shown until the player walks or casts
## again, the room taking it in after 3 s. Shown only: the room never reads or writes the save, and what anyone catches,
## and the Energy it takes, is still their own save's command (cast_line / reel_line, parcels/fishing.ts); two players may
## stand on one spot (owner SEN-Q-465). The shared people pill sits left of the place chip (SEN-Q-492 R2); no HUD key is
## added. A page over the pier (suspend) leaves the room and comes back into it on resume; leaving the pier leaves it. As
## the Washington Square room, Block and Report are SEN-C-330's layer (room_safety.gd) over the pier's HUD: the pill
## opens the layer's people drawer (`Aquatic Park · Layer n`), a tap on another player's figure their name card (tap_scene
## asks `safety` first), Android Back closes its top layer, a page over the pier and leaving close it.
## C-394: the fixed emotes (parcel_emotes.gd, SEN-C-327 图 3 3A): a tap on the player's own figure while they stand (not
## walking, not fishing) opens the ring of four over the head; a key puts its bubble over the head for 2 s (Wave its clip,
## the others a hop) and tells the room, whose other players show it over this player's name. No HUD key is added.
## C-530 (SEN-Q-835 R5; SEN-C-515 D-1388 图 4): the room channel's chat bar over the bottom left (parcel_room_chat.gd):
## the latest lines over a `Message` pill, which opens the channel drawer in the safety layer's stack; a line said rises
## over its speaker's head. With the room only, and only for a player the age page lets through. While the drawer is up the
## bait chip steps aside (the keys go under an open drawer, v3 C-L4).
## C-828 (SEN-C-826, the owner's SEN-Q-1329): the bar is the bottom chat dock (the public screen, the input pill and the
## mic key in the row; typing straight in over the keyboard, no drawer). The bait chip stays at x 264 on the row, out of
## the way while typing. From the cast to the result (the fishing panel up: Wait / Hook / Reel at the foot) the dock folds
## to its left chip and comes back after (the chip on PHONE_LAYER, over the panel's input shield, V-2945); a bite while
## typing ends typing (the Hook key shows), the words kept. The scene
## row keeps the team pill alone while the dock holds the mic key.
## SEN-C-598 (design SEN-C-597 D-1630 frames 3, 4; owner SEN-Q-964): the farm's phone button at the right, at the farm's
## height, the Hook key (centred at the foot) left where it is. It stands on its own layer (PHONE_LAYER) over the fishing
## panel's input shield, so it opens the phone while a line is out; the phone's scrim then takes every touch, the thumb
## key's too, and the cast goes on under it. Like the bait chip it steps aside under the safety layer's drawers and cards.
## SEN-C-796 (R40 / R50, C-748 final §12): the fishing edge is ten spots by Fishing level (the rules' `fishing.spots`, Dock at
## the foot's inner side, then each side's stretches outward, Salmon Point at the belvedere's north). Tapping the water walks
## to the nearest fishing point as C-297 has it, among the spots open to this save only (cast_plan, _open_spots); the spot it
## stands in decides the fish, experience and coins. The server still refuses a locked one (`Fishing Lv7 needed` /
## `Carbon Rod needed`, the panel's notice). Each spot has a sign over its stretch (SpotTags:
## level and name, a lock while locked), hidden while the panel is up.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
## SEN-C-777 (R20, R37): the fish traps by the entrance (a facility button and strip) and their panel.
const PierTraps = preload("res://scenes/dynamic_farm/pier_traps.gd")
const TrapsPanel = preload("res://scenes/dynamic_farm/traps_panel.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Entry = preload("res://scenes/dynamic_farm/town_entry.gd")
## SEN-C-778 (R48; LOCK-19 reconsidered, SEN-Q-1231 ②): the tackle stall by the way in and the panel it opens (ParcelTown's
## TACKLE_STALL: no keeper, no greeting). Rods and baits are sold here, no longer at Jasmine's.
const TackleStall = preload("res://scenes/dynamic_farm/tackle_stall.gd")
const Town = preload("res://scenes/dynamic_farm/parcel_town.gd")
const PierPanel = preload("res://scenes/dynamic_farm/parcel_fishing_panel.gd")
const CameraRules = preload("res://modules/farm/farm_camera.gd")
const ElasticZoom = preload("res://modules/p0/p0_elastic_zoom.gd")
const RoomOnline = preload("res://modules/dynamic_farm/parcel_room_online.gd")
const RoomSafety = preload("res://scenes/dynamic_farm/room_safety.gd")
## SEN-C-542: the voice team's pill and mic key on the scene's own layer (SEN-Q-871 V2).
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
const SafetyApi = preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const OnlineCrowd = preload("res://modules/net/online_crowd.gd")
const PierKitWarmup = preload("res://scenes/dynamic_farm/pier_kit_warmup.gd")
const Emotes = preload("res://modules/dynamic_farm/parcel_emotes.gd")
const RoomChat = preload("res://modules/dynamic_farm/parcel_room_chat.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const SpotTags = preload("res://scenes/dynamic_farm/pier_spot_tags.gd")
## SEN-C-598: the phone button's layer, over the fishing panel's (FishingPanel: 30).
const PHONE_LAYER := 31
const PIER_SCENE := "res://scenes/aquatic_park/aquatic_park_pier.tscn"
const CITY := "San Francisco"
## The walk's cell (FarmBlueprint): fine enough for a 2.4 m deck.
const CELL_M := 0.25
## A cast lands MIN_CAST_M–MAX_CAST_M from where the player stands, toward the tap.
const MIN_CAST_M := 1.5
const MAX_CAST_M := 5.0
## Within this of the edge point counts as there.
const ARRIVE_M := 0.15
## C-297: without the rules' pier (a build before it), the model's own contours with these numbers.
## A diagonal step's length in cells.
const DIAGONAL := 1.4142135623730951
## C-368: frames after the pier is first ready, or after a cast ends, before the next cast's presentation is built ahead.
const NEXT_VIEW_FRAMES := 20
## C-368: frames from the pier's being ready to the kit's first shader build, and between its two builds.
const KIT_WARM_GAP := 6
## C-368 (V-1347, Q-619): the file in the app's cache that records the kit's stepped drawing as done on this build,
## renderer and driver (kit_warm_key): a visit that finds it draws the kit in its way in's frame (kit_hot).
const KIT_WARM_MARK := PierKitWarmup.MARK
## The walk's 8 neighbours, in walk_field's order.
const WALK_STEPS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1),
	Vector2i(-1, 1), Vector2i(-1, -1)]
const PIER_DEFAULTS := {"reach_m": 1.0, "tap_weight": 0.5, "require_spot": false}
## C-341: the physics layer of TapShore (the model's meshes, for a tap's ray only: nothing moves against it).
const SHORE_LAYER := 1 << 19
## The pinch's reach: the camera's size from VIEW_RANGE.x to VIEW_RANGE.y times the walking view. C-348 (SEN-Q-534, PM's
## default): the P0 pond's (p0_pond.gd, ElasticZoom 0.68–1.4: about 0.71–1.47), was the farm's 0.8–1.4. The zoom
## (ElasticZoom.value, > 1 closer, the farm's direction since C-296) is its inverse.
const VIEW_RANGE := Vector2(1.0 / 1.4, 1.0 / 0.68)
const ZOOM_RANGE := Vector2(1.0 / VIEW_RANGE.y, 1.0 / VIEW_RANGE.x)
## C-348: the fishing camera. Framing as the P0 pond's (fishing_focus): FLOAT_ROOM px between the float and the screen's
## side the reel gauge takes, FLOAT_EDGE on the other; it eases at FISH_EASE (the cast's pan, about 0.4 s), at BITE_EASE
## (about 0.3 s) when the bite frames again. A dragged view keeps the player or the float LOOK_KEEP_PX inside the
## screen: past that a drag moves it LOOK_GIVE as far and it springs back at LOOK_SPRING once the finger lifts.
const FLOAT_ROOM := 100.0
const FLOAT_EDGE := 24.0
const FISH_EASE := 7.0
const BITE_EASE := 10.0
const LOOK_KEEP_PX := 24.0
const LOOK_GIVE := 0.35
const LOOK_SPRING := 12.0
## The panel's phases that take no gestures: the reel and its settling.
const REEL_PHASES := ["playing", "settling"]
## The P0 pond's float and line at the walking scale.
const FLOAT_SCALE := 1.6
const CATCH_POP := 1.5
const LINE_PX := 1.5
const LINE_INK := PierKitWarmup.LINE_INK
## C-351: the splash's sounds, by name. C-692 (SEN-C-690 D-1873 §2.4 P3–P7, tools/audio/play_sfx.py) gives each moment
## its own in place of C-351's borrowed gather sounds: the bite's two urgent plops, the lift's swish, the fish breaking
## the water, the slack line of an escape, and the reel's clicks looping while it reels. Sfx plays them (its table's
## levels, no pitch jitter: C-690 none for these).
const SPLASH_SOUNDS := {"bite": "sfx_fish_bite", "lift": "sfx_fish_lift", "breach": "sfx_fish_breach",
	"escape": "sfx_fish_escape", "reel": "sfx_fish_reel_loop"}
## C-359 (C-351#29, V-1243): under GL Compatibility each cast had two more single-frame stalls (120–150 ms on the emulator)
## than without the splash, at its first rings and its first spray: the splash's scene and shaders were freed with each
## cast's last splash and built again at the next. The landing's white ring (FishingPresentation's own material, new
## each cast) is built again each cast too; without the splash that falls in the cast's first frame, with it on its own
## at the landing. The pier holds the scene and one ring material (handed to each cast) while it stands, and on the way
## in draws one emitter and one ring unseen for a couple of frames (FishingSplash.warm) so their shaders are built before
## the first cast.
const SPLASH_SCENE := "res://assets/dynamic_farm/fishing_splash/fishing_splash.tscn"
## Where the warming emitter sits, in front of the pier camera (its local -Z), well inside its near and far planes.
const SPLASH_WARM_AT := Vector3(0, 0, -2.0)
## The stand-in pier (no SEN-C-233 model): a deck 2.4 m wide and 16 m long out from the entrance, water round it.
const STAND_IN_WATER_Y := -1.45
## Reading the save (C-256): a slow device's first frames after the trip stall past ApiClient's 10 s, and Godot's
## HTTPRequest counts its timeout in real time while it only moves the connection on a frame, so a read sent just before
## the stall times out without reaching the server. The read waits for CALM_FRAMES frames each within CALM_FRAME_MS (at
## most SETTLE_FRAMES), and a failed read is tried again READ_TRIES times in all, read_retry_s apart, before the toast;
## a tap on the water reads again.
const READ_TRIES := 3
const READ_RETRY_S := 1.5
const CALM_FRAMES := 2
const CALM_FRAME_MS := 250
const SETTLE_FRAMES := 60
## C-347: a tap on the water this soon after fishing ends (SEN-C-298 §2.2 step 10: 0.6 s) does not cast.
const RECAST_GUARD_MS := 600
## C-347: the result's float starts this far above the player's head, as the farm's floats above what gave them.
const FLOAT_ABOVE := 40.0
## C-329: the reel's hold and fish go to the room at most this often (P0's pond).
const LINE_SEND_S := 0.25
## C-329: the pier's room (C-326; assets/farm/data/dynamic_farm.json `online.rooms`).
const ROOM_ID := "df-pier:aquatic_park"
## C-329: the people pill and the place chip, this far apart (D-819 1A).
const PILL_GAP := 8

## A read of the save (ensure_farm) has finished: whether the farm is in hand.
signal farm_ready(ok: bool)
## C-329: the people pill's tap (SEN-C-330's drawer).
signal people_pressed

var store: RefCounted
var parcel_id := ""
var place_name := Entry.PIER.title
var farm := {}
var farm_version := -1
## Server time minus this device's clock at the last answer.
var server_offset := 0
var busy := false
## Seconds between the read's tries (tests shorten it).
var read_retry_s := READ_RETRY_S
var pier: Node3D
var walk_polygon := PackedVector2Array()
var stand_polygon := PackedVector2Array()
var fish_edge := PackedVector2Array()
var water_polygon := PackedVector2Array()
var water_y := STAND_IN_WATER_Y
var entrance := Vector3.ZERO
var bp: FarmBlueprint
var grid: BlueprintGrid
var actor: P0Actor
var cam: Camera3D
var panel: PierPanel
var view: FishingPresentation
## C-368: the next cast's presentation, built ahead and hidden (null when none is); frames until it is built (-1: not due).
var next_view: FishingPresentation
var _next_view_in := -1
## C-351: what the fishing splash and its sounds did, in order, across casts (FishingPresentation.fx_log; for tests).
var fishing_fx_log: Array = []
## C-359: the fishing splash on (the game); off only for a measurement's control (set before the pier enters the tree).
var splash_fx := true
## C-359: the splash's scene and a landing ring's material, held while the pier stands (null with the splash off).
var splash_scene: PackedScene
var ring_material: StandardMaterial3D
## C-368: the rod's, line's and ovals' materials and sphere every cast is built from, held while the pier stands
## (FishingPresentation.fishing_kit).
var fishing_kit: Dictionary = {}
## C-368: the kit's unseen drawing (FishingPresentation.KitWarm): all of it in the way in's frame (kit_hot), else set
## going step by step once the pier is ready (null once done).
var kit_warm: FishingPresentation.KitWarm
## C-368 (Q-619): this visit found the mark of a finished stepped drawing for kit_warm_key (_kit_warm_due false): the
## kit is drawn in the way in's frame, with nothing after it.
var kit_hot := false
## C-376: the process's kit was drawn whole before this visit (on the map, PierKitWarmup, or at an earlier visit): nothing
## of it is drawn after ready. Under Forward Mobile the visit is hot whatever the mark says (drawn on the way in); under GL
## Compatibility not drawn at all.
var kit_ready := false
## C-368 (V-1347): the renderer kit_warm_key names ("": the running one) and where the mark is kept ("": the app's cache,
## KIT_WARM_MARK); tests set them (before the pier enters the tree).
var render_method := ""
var kit_mark_path := ""
## C-368 (V-1347): a cast is begun (the player still, facing the water) and opens in the next frame (_begin_fishing).
var _opening := false
## C-368: the pier was ready (its save read, no command out) at least once: the kit's warming and the next cast's
## presentation are then due.
var _settled := false
var toast: ToastLayer
## C-250: the farm top bar's Energy chip (LOCK-06, the C-186 clay capsule) as is; display only here (no LOCK-09 panel).
var energy_chip: UiEnergyChip
## SEN-C-623 (design SEN-C-622 图 2, owner SEN-Q-971, LOCK-06): the farm's coins capsule, under the top bar at the right
## (its first row is full), following the save's replies (parcel_coins.gd).
var coins: ParcelCoins.Capsule
## The bait for the next cast ("" none), picked on the bait chip from what the bag holds.
var bait := ""
## A tap on the water waiting for the player to reach its edge point: {origin, target}.
var plan := {}
var _hud: CanvasLayer
var _pad: Control
var _top: HBoxContainer
var _voice_row: Control   # SEN-C-542
var _bait_key: UiGlassButton
var _bait_count: Label
var _focus := Vector3.ZERO
var _normal_size := 7.0
var _zoom := 1.0
var _pinch = ElasticZoom.new(ZOOM_RANGE.x, ZOOM_RANGE.y)
## C-348: while fishing, the player moved the view (a drag or a pinch): the framing waits for a double tap, a bite with the
## float off the band, or the reel. `_frame_ease` is the framing's rate now; `_fish_phase` the panel's phase last frame;
## `_dragging` a finger drags the view; `_zoom_at` the last pinch's centre (the zoom keeps the ground under it).
var _look := false
var _frame_ease := FISH_EASE
var _fish_phase := ""
var _dragging := false
var _zoom_at := Vector2.INF
## C-348: the panel closed: the view holds where fishing left it until the player walks, then eases back to following.
var _parked := false
var _settling := false
var _leaving := false
var _suspended := false
var _joy := Vector2.ZERO
## The device's locale while the pier is open (the panel's P0 strings go through L10n, so the pier is English like the
## rest of the dynamic farm, C-82#48; the profile page does the same).
var _locale := ""
var _reading := false
## C-261: the cast waiting for the read ({origin, target}, {} none), since when (ms), and which wait it is (a later wait or
## walking away moves it on, so the earlier one casts nothing).
var waiting := {}
var _waiting_since := 0
var _wait_id := 0
## C-261: the pending spinner over the waiting player.
var wait_spinner: UiSpinner
## C-297: the spot the line is cast from ([x, z], cast_line's `spot`; [] none) and the spots that fish (cell centres to the
## cm, worked out once).
var fishing_spot := []
var _spots: Array[Vector2] = []
var _spots_ready := false
## C-368: fish_spots worked out on a worker from the way in (WorkerThreadPool task, -1 none) and what it found.
var _spots_task := -1
var _spots_found: Array[Vector2] = []
## C-382: a tap on the water that came before the worker's spots ({water, bay, double}; {} none): planned in the frame
## they come in (_process), the frames between drawn as ever.
var tap_waiting := {}
## C-368: each walk grid cell's index in _spots (-1: no spot), with the spots.
var _spot_at := PackedInt32Array()
var _spot_at_found := PackedInt32Array()
## C-368: walk_field's search kept from the last start cell (_walk_from): metres by cell index (final once settled, INF
## unreached), its heap, and the spots' cells it has settled, nearest first.
var _walk_start := Vector2i.ZERO
var _walk_m := PackedFloat64Array()
var _walk_heap_m := PackedFloat64Array()
var _walk_heap_c := PackedInt32Array()
var _walk_reached := PackedInt32Array()
## C-368: the walk grid's walkable cells by index ((y - grid_origin.y) * grid.x + x - grid_origin.x; 1 walks), read
## once from bp's mask (which never changes while the pier stands) for walk_field.
var _walk_cells := PackedByteArray()
## C-341: the model's land and fittings for a tap's ray (_on_bay).
var shore: StaticBody3D
## C-347: when fishing last ended (Time.get_ticks_msec(); -RECAST_GUARD_MS never), and the last result's float.
var _ended_ms := -RECAST_GUARD_MS
var result_float: UiGainFloat
var _hud_root: Control
## C-329: the signed-in ApiClient the room joins with (null or no token: no room); the room (null: one player here), the
## others in it, their names, the people pill, and the layer of world hints the names draw over.
var online_client: ApiClient
var online: P0Online
var crowd: Node3D
var player_tags: RoomOnline.NameTags
## SEN-C-796: the fishing spots' signs (pier_spot_tags.gd).
var spot_tags: SpotTags
var people_pill: RoomOnline.PeoplePill
var world_hints: Control
## SEN-C-777: the fish traps' button and strip, and their panel while open.
var traps_facility: Control
var traps_panel: Control
var _traps_opening := false
## SEN-C-330's safety layer (Block / Report, room_safety.gd once the room is attached): pick(screen: Vector2) -> bool takes
## a scene tap first; close() when the pier is left. null without a room.
var safety: Object
## C-394: the fixed emotes (parcel_emotes.gd): the ring over the head and the bubbles over heads; over the other players'
## names, under the bar.
var emotes: Emotes.Layer
## C-530: the room channel's chat bar and the bubbles over heads (parcel_room_chat.gd), under the bar and the keys.
var chat: RoomChat
## C-604: a computer's keyboard (an Android emulator's): the keys walk, press the thumb button, open the chat.
var keys: PlayKeys
## C-329: the last line told the room (none yet), and the time left before the reel's hold and fish go again.
var _line_sent := {"phase": "none"}
var _line_left := 0.0
## SEN-C-598: the phone button, its layer and the home's save the map handed in (until the pier's own read).
var phone_key: Control
var phone_layer: CanvasLayer
var phone_arg := {}
## SEN-C-778: the tackle stall's world key (null on a deck with no room for it), its panel while open, and a walk to it.
var tackle_key: Control
var stall: Control
var _stall_walk := false

func setup(args: Dictionary) -> void:
	store = args.get("store") as RefCounted
	parcel_id = str(args.get("parcel_id", ""))
	phone_arg = args.get(PhoneKey.ARG, {})
	var client = args.get("client", store.get("client") if store != null and "client" in store else null)
	online_client = client as ApiClient if client is ApiClient else null

func _ready() -> void:
	name = "ParcelPier"
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	_build_world()
	_warm_splash()
	_build_walk()
	_build_actor()
	_build_hud()
	panel = PierPanel.new()
	panel.name = "PierFishing"
	panel.gauge_right = PhoneKey.COLUMN_W   # SEN-C-598: the reel gauge's right edge at most the screen's less 60
	add_child(panel)
	panel.closed.connect(_end_fishing)
	panel.visibility_changed.connect(_fit_stop_room)   # C-645: the Stop key's room at the top row's end
	panel.stowed.connect(_float_result)
	panel.cast_started.connect(func(): _tell_line(0.0))   # C-329: the cast goes to the room as it starts, its reply or not
	# C-268: while the panel is open the toasts sit above its thumb key (after the panel's own deferred fit), and a tap
	# on a toast under the panel's input shield still closes it.
	panel.opened.connect(func(_site): _dock_toast.call_deferred())
	(panel.get_node("FishingInputShield") as Control).gui_input.connect(_on_shield_input)
	_build_crowd()
	emotes.crowd = crowd
	if RoomOnline.can_join(online_client): attach_online(RoomOnline.connection(online_client))
	ensure_farm()

func _exit_tree() -> void:
	if not _locale.is_empty(): TranslationServer.set_locale(_locale)
	if _spots_task >= 0: _take_spots()   # the worker reads the pier: done before it goes
	if online: online.stop()
	_close_safety()

# ---------------------------------------------------------------- world
func _build_world() -> void:
	# C-376: the environment and sun the map's kit warm-up draws under too (its programs and pipelines are built for them).
	var env := WorldEnvironment.new()
	env.environment = PierKitWarmup.environment()
	add_child(env)
	add_child(PierKitWarmup.sun())
	cam = Camera3D.new()
	cam.name = "PierCamera"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(cam)
	cam.make_current()
	_normal_size = CameraRules.close_view_size(get_viewport().get_visible_rect().size) * CameraRules.P0_VIEW_K
	var packed := load(PIER_SCENE) as PackedScene if ResourceLoader.exists(PIER_SCENE) else null
	pier = packed.instantiate() as Node3D if packed != null else null
	if pier != null and read_contours(pier):
		add_child(pier)
	else:
		if pier != null: pier.free()
		pier = stand_in()
		read_contours(pier)
		add_child(pier)
	_build_shore()
	# SEN-C-778: the tackle stall on the deck by the way in (none where the deck does not hold it).
	tackle_key = TackleStall.new(self)
	if not tackle_key.build(pier, entrance, walk_polygon):
		tackle_key.free()
		tackle_key = null

## C-368 (V-1347): what the kit's drawing is recorded under (_kit_warmed) as done once: the build and engine, the renderer
## and the driver.
## C-381 (C-368#126): and the kit itself (FishingPresentation.kit_digest: its materials' settings, colours and drawing
## steps), so a build with a changed kit is cold once on the same engine and driver. The project's version
## (application/config/version) is unset in the packages and the Android versionCode cannot be read from a script, so
## the build is told apart by its kit, the part of it this mark is about.
func kit_warm_key() -> String:
	return PierKitWarmup.key(_render_method())

func _render_method() -> String:
	return render_method if render_method != "" else RenderingServer.get_current_rendering_method()

func _kit_mark() -> String:
	return PierKitWarmup.mark_path(kit_mark_path)

## C-368: the mark's content ("" when there is none).
func _kit_record() -> String:
	var mark := _kit_mark()
	return FileAccess.get_file_as_string(mark) if FileAccess.file_exists(mark) else ""

## C-368 (Q-619): whether this visit is a cold one, its kit drawn step by step after the pier is ready: no mark of a
## finished stepped drawing for this kit_warm_key (a first visit after installing, a cleared cache, another build, renderer
## or driver). The mark sits in the app's cache, with the driver's shader cache. It only decides in which frames the kit's
## shaders are built, never whether: a wrong guess slows that one way in, not a cast.
func _kit_warm_due() -> bool:
	return _kit_record() != kit_warm_key()

## C-368: the stepped drawing is done: marked for this kit_warm_key, and the next cast's presentation is built ahead next.
func _kit_warmed() -> void:
	PierKitWarmup.mark(kit_mark_path, render_method)
	printerr("C368_KIT_WARM marked key=%s" % kit_warm_key())
	if not is_instance_valid(next_view) and not is_instance_valid(view): _next_view_in = KIT_WARM_GAP

## C-359: holds the splash's scene and a ring material, and draws an emitter and a ring unseen in front of the camera
## until their shaders are built; they go once done (or with the pier).
## C-368 (C-359#29, V-1292): each cast's rod, line, float, reel and landed fish were new materials too, freed with the
## cast and built again at the next: one stall at every cast on the phone (Vulkan 226–508 ms, GL Compatibility 177–383
## ms). The pier also holds their kit (FishingPresentation.fishing_kit; with the splash off too), hands it to every cast,
## and puts its unseen drawing here as well (FishingPresentation.KitWarm, its own node). V-1325: in the frames after the
## way in those builds took 1.2 s of a phone's first run under GL Compatibility, so the drawing waits for the pier to be
## ready (_process) and then builds one shader pass every KIT_WARM_GAP frames.
## V-1347: under Forward Mobile the kit's materials and their meshes, merely made and put in the tree hidden on the way
## in, still cost its frames 0.39 s on a phone's first run: the kit starts empty and KitWarm makes each part in the
## frame it draws it. V-1347 also skipped the drawing under GL Compatibility once an install had drawn it (51–106 ms
## frames after ready), expecting the driver's cache to serve a later run's first cast: it did not (below).
## Q-619 (V-1360): a process builds the kit's shaders once whatever a driver cache holds (a GL later run's first cast drew
## for 120-145 ms; Forward Mobile's later runs built the kit in frames after ready, 138-178 ms). A hot visit (the mark
## found: kit_hot) makes the whole kit and draws all its steps in the way in's own frame, which builds the pier's every
## shader anyway (2.6-3.0 s on the phone); the drawing goes a frame later and nothing follows the pier's being ready but
## the next cast's presentation built ahead. A cold one (no mark) keeps the stepped drawing after ready, and marks it.
## C-376: the kit is the process's (PierKitWarmup.kit), drawn on the map before the pier opens (or at an earlier visit):
## then (kit_ready) its shaders are built. Under GL Compatibility the map's programs serve the pier as they are (a desktop's
## first visit then drew no frame over 20 ms after ready): nothing is drawn, the drawing (no step left) only finishing
## after ready. Under Forward Mobile drawing it in the pier's own world still cost a desktop's lavapipe frame 0.2 s once
## (the line's transparent pass), so the visit is hot whatever the mark says: drawn whole on the way in, where any such
## cost goes into the way in's long frame rather than after ready or into a cast's. A cold visit after a drawing the map
## left unfinished draws only the steps left; once finished, either leaves the kit drawn for the process.
## C-381 (C-368#141): the C368_KIT_WARM lines go out with printerr: logcat's godot tag at the error level, the one a
## release package keeps on phones that drop the rest (vivo V2121A, log.tag=E), as PARCEL_LOAD's.
func _warm_splash() -> void:
	fishing_kit = PierKitWarmup.kit
	var record := _kit_record()
	kit_ready = PierKitWarmup.done()
	kit_hot = _render_method() != "gl_compatibility" if kit_ready else record == kit_warm_key()
	printerr("C368_KIT_WARM %s mark=%s key=%s match=%s steps_done=%d" % ["ready" if kit_ready else "hot" if kit_hot else "cold",
		JSON.stringify(record) if record != "" else "none", kit_warm_key(), record == kit_warm_key(), PierKitWarmup.steps_done])
	kit_warm = FishingPresentation.KitWarm.new(fishing_kit, LINE_INK)
	kit_warm.gap = KIT_WARM_GAP
	kit_warm.finished.connect(PierKitWarmup.all_drawn)
	cam.add_child(kit_warm)
	kit_warm.position = SPLASH_WARM_AT
	if kit_hot: kit_warm.draw_now()
	else:
		kit_warm.step = PierKitWarmup.steps_done
		kit_warm.finished.connect(_kit_warmed)
	if not splash_fx: return
	splash_scene = load(SPLASH_SCENE) as PackedScene
	ring_material = FishingPresentation.landing_ring_material()
	var warm := Node3D.new()
	warm.name = "FishingWarm"
	cam.add_child(warm)
	warm.position = SPLASH_WARM_AT
	_warm_pier_surfaces(warm)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = TorusMesh.new()
	ring.material_override = ring_material
	ring_material.albedo_color.a = 0.0   # unseen; each cast's presentation sets it every frame it shows the ring
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	warm.add_child(ring)
	var fx := splash_scene.instantiate() as Node3D
	fx.name = "Splash"
	warm.add_child(fx)
	fx.connect("warmed", warm.queue_free)
	fx.call("warm")

## Warm the flat bay and the shared finish of the imported promenade.
func _warm_pier_surfaces(warm: Node3D) -> void:
	var bay := pier.get_node_or_null("Bay") as MeshInstance3D
	var promenade := pier.get_node_or_null("Promenade")
	if bay == null or promenade == null: return   # plain stand-in
	_warm_surface(warm, bay, "BaySurface")
	for node in promenade.find_children("*", "MeshInstance3D", true, false):
		var piece := node as MeshInstance3D
		if not piece.mesh or piece.mesh.get_surface_count() != 1: continue
		var finish := piece.get_active_material(0) as ShaderMaterial
		if finish and finish.shader and finish.shader.resource_path == "res://assets/aquatic_park/pier_finish.gdshader":
			_warm_surface(warm, piece, "PierFinish")
			break

## Submit the same vertex format + material in the existing two-frame warmup.
## Subpixel, not hidden/transparent: no visible patch or new render variant.
func _warm_surface(warm: Node3D, source: MeshInstance3D, label: String) -> void:
	var sample := MeshInstance3D.new()
	sample.name = label
	sample.mesh = source.mesh
	sample.material_override = source.get_active_material(0)
	sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sample.scale = Vector3.ONE * (0.0001 / maxf(1.0, source.get_aabb().size.length()))
	warm.add_child(sample)

## C-341: every mesh of the model but the bay, as one collision body on SHORE_LAYER that a tap's ray meets (_on_bay).
func _build_shore() -> void:
	shore = StaticBody3D.new()
	shore.name = "TapShore"
	shore.collision_layer = SHORE_LAYER
	shore.collision_mask = 0
	add_child(shore)
	for node in pier.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if mesh.mesh == null or mesh == pier.get_node_or_null("Bay"): continue
		var shape := mesh.mesh.create_trimesh_shape()
		if shape == null: continue
		var body := CollisionShape3D.new()
		body.shape = shape
		shore.add_child(body)
		body.global_transform = mesh.global_transform

## C-341: whether a tap's ray from the camera reaches the water at `water` without meeting the model's land or fittings.
func _on_bay(screen: Vector2, water: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(cam.project_ray_origin(screen), water, SHORE_LAYER)
	ray.hit_back_faces = true
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

## The model's contours and entrance (C-233#72); false when one is missing or too short.
func read_contours(node: Node3D) -> bool:
	for key in ["walk_polygon", "stand_polygon", "fish_edge", "water_polygon"]:
		var v = node.get_meta(key, null)
		if not v is PackedVector2Array or (v as PackedVector2Array).size() < (2 if key == "fish_edge" else 3): return false
	walk_polygon = node.get_meta("walk_polygon")
	stand_polygon = node.get_meta("stand_polygon")
	fish_edge = node.get_meta("fish_edge")
	water_polygon = node.get_meta("water_polygon")
	var mark := node.get_node_or_null("Entrance") as Node3D
	entrance = mark.position if mark != null else Vector3(walk_polygon[0].x, 0, walk_polygon[0].y)
	var bay := node.get_node_or_null("Bay") as Node3D
	water_y = bay.position.y if bay != null else float(node.get_meta("water_y", STAND_IN_WATER_Y))
	return true

## A plain pier for builds without SEN-C-233's model: a deck from the entrance at z 0 out to z −16, 2.4 m wide, water
## round it 1.45 m down; the same four contours.
static func stand_in() -> Node3D:
	var root := Node3D.new()
	root.name = "StandInPier"
	var deck := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2.4, 0.3, 16.0)
	deck.mesh = box
	deck.position = Vector3(0, -0.15, -8.0)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.77, 0.74, 0.63)
	box.material = wood
	root.add_child(deck)
	var bay := MeshInstance3D.new()
	bay.name = "Bay"
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	var sea := StandardMaterial3D.new()
	sea.albedo_color = Color(0.28, 0.63, 0.73)
	plane.material = sea
	bay.mesh = plane
	bay.position = Vector3(0, STAND_IN_WATER_Y, -8.0)
	root.add_child(bay)
	var mark := Marker3D.new()
	mark.name = "Entrance"
	mark.position = Vector3(0, 0, -0.5)
	root.add_child(mark)
	root.set_meta("walk_polygon", PackedVector2Array([Vector2(-1.1, 0), Vector2(1.1, 0), Vector2(1.1, -15.9), Vector2(-1.1, -15.9)]))
	root.set_meta("stand_polygon", PackedVector2Array([Vector2(-1.1, -1), Vector2(1.1, -1), Vector2(1.1, -15.9), Vector2(-1.1, -15.9)]))
	root.set_meta("fish_edge", PackedVector2Array([Vector2(-0.9, -1), Vector2(-0.9, -15.7), Vector2(0.9, -15.7), Vector2(0.9, -1)]))
	root.set_meta("water_polygon", PackedVector2Array([Vector2(-20, 0.5), Vector2(-1.25, 0.5), Vector2(-1.25, -16.1), Vector2(1.25, -16.1),
		Vector2(1.25, 0.5), Vector2(20, 0.5), Vector2(20, -28), Vector2(-20, -28)]))
	return root

# ---------------------------------------------------------------- walking
## The deck as a FarmBlueprint grid (as PondWalk builds a pond's): a cell walks when its centre is inside walk_polygon.
func _build_walk() -> void:
	var box := Rect2(walk_polygon[0], Vector2.ZERO)
	for p in walk_polygon: box = box.expand(p)
	bp = FarmBlueprint.new()
	bp.layout_patch_id = "aquatic_park_pier"
	bp.cell_m = CELL_M
	bp.cell_mm = roundi(CELL_M * 1000)
	var lo := Vector2i(floori(box.position.x / CELL_M), floori(-box.end.y / CELL_M))
	var hi := Vector2i(floori(box.end.x / CELL_M), floori(-box.position.y / CELL_M))
	var rows := PackedStringArray()
	# SEN-C-778: no one walks through the tackle stall.
	var stall_foot := TackleStall.foot(entrance) if tackle_key != null else PackedVector2Array()
	for j in range(lo.y, hi.y + 1):
		var row := ""
		for i in range(lo.x, hi.x + 1):
			var w := Vector2((i + 0.5) * CELL_M, -(j + 0.5) * CELL_M)
			var walks := Geometry2D.is_point_in_polygon(w, walk_polygon)
			if walks and not stall_foot.is_empty() and Geometry2D.is_point_in_polygon(w, stall_foot): walks = false
			row += "1" if walks else "0"
		rows.append(row)
	bp.grid_origin = lo
	bp.grid = hi - lo + Vector2i.ONE
	bp.play_area_m = maxf(box.size.x, box.size.y)
	bp.play_area_mm = roundi(bp.play_area_m * 1000)
	bp.masks = {"walkable": rows}
	bp.anchors = {"spawn": bp.world_to_cell(entrance)}
	grid = BlueprintGrid.new(bp)
	_walk_cells.resize(bp.grid.x * bp.grid.y)
	for j in bp.grid.y:
		for i in bp.grid.x: _walk_cells[j * bp.grid.x + i] = 1 if rows[j][i] == "1" else 0
	_spots_task = WorkerThreadPool.add_task(_find_spots.bind(pier_rules().duplicate(true)), false, "pier fish spots")

func _build_actor() -> void:
	actor = P0Actor.new()
	actor.name = "Player"
	add_child(actor)
	actor.setup(bp, grid, cam, walkable_point(entrance))
	_focus = actor.position
	_place_camera()

## The nearest point the walk can stand on (a cell's centre inside walk_polygon), or `p` itself when it can.
func walkable_point(p: Vector3) -> Vector3:
	var c := bp.world_to_cell(p)
	if bp.is_walkable(c): return Vector3(p.x, 0, p.z)
	var best := Vector3.INF
	for j in bp.grid.y:
		for i in bp.grid.x:
			var cell := bp.grid_origin + Vector2i(i, j)
			if not bp.is_walkable(cell): continue
			var w := bp.cell_to_world(cell)
			if best == Vector3.INF or w.distance_squared_to(p) < best.distance_squared_to(p): best = w
	return best if best != Vector3.INF else Vector3(p.x, 0, p.z)

## C-297: the rules' pier (dynamic_farm.json `fishing.pier`: the deck, the water, how near fishes), or the model's own
## contours with PIER_DEFAULTS when the rules have none.
func pier_rules() -> Dictionary:
	var rule: Dictionary = ParcelFarm.rules().get("fishing", {}).get("pier", {})
	if not rule.is_empty(): return rule
	var out := PIER_DEFAULTS.duplicate()
	for key in ["walk_polygon", "water_polygon"]:
		var pts := []
		for q in (walk_polygon if key == "walk_polygon" else water_polygon): pts.append([float(q.x), float(q.y)])
		out[key] = pts
	return out

## Every spot one fishes from: a walkable cell's centre, to the cm, on which fishable_spot holds (any edge alike).
## C-368: worked out on a worker from the way in (the first tap on the water worked them all out in its frame: on the
## desktop ~0.2 s); a call before it is done waits for it.
## C-382 (C-368#141): a tap on the water in the first ~0.5 s after the way in waited for it so in its own frame (387 ms
## on a phone): the tap now waits as tap_waiting, frames going on, and is planned once the spots are in.
func fish_spots() -> Array[Vector2]:
	if not _spots_ready:
		if _spots_task >= 0: _take_spots()
		else:
			_find_spots(pier_rules())
			_adopt_spots()
	return _spots

## C-368: the worker's spots, once it is done (waits for it otherwise).
func _take_spots() -> void:
	WorkerThreadPool.wait_for_task_completion(_spots_task)
	_spots_task = -1
	_adopt_spots()

func _adopt_spots() -> void:
	_spots = _spots_found
	_spot_at = _spot_at_found
	_spots_ready = true
	_walk_m = PackedFloat64Array()   # a search from before has not marked the spots it settled

## C-368: fish_spots' search, on the worker: reads only bp and the walk grid (neither changes while the pier stands) and
## `rule` (its own copy, read on the main thread), writes only _spots_found and _spot_at_found.
func _find_spots(rule: Dictionary) -> void:
	var found: Array[Vector2] = []
	var spot_at := PackedInt32Array()
	spot_at.resize(bp.grid.x * bp.grid.y)
	spot_at.fill(-1)
	for j in bp.grid.y:
		for i in bp.grid.x:
			var cell := bp.grid_origin + Vector2i(i, j)
			if _walk_cells[j * bp.grid.x + i] == 0: continue
			var w := bp.cell_to_world(cell)
			var at := Vector2(snappedf(w.x, 0.01), snappedf(w.z, 0.01))
			if bp.world_to_cell(Vector3(at.x, 0, at.y)) == cell and Fishing.fishable_spot(rule, at.x, at.y):
				spot_at[j * bp.grid.x + i] = found.size()
				found.append(at)
	_spots_found = found
	_spot_at_found = spot_at

## How far one walks from `from` to each walkable cell (metres; 8 neighbours, a diagonal only past two open sides): cell → m.
func walk_field(from: Vector3) -> Dictionary:
	var start := bp.world_to_cell(walkable_point(from))
	var s := start - bp.grid_origin
	if s.x < 0 or s.y < 0 or s.x >= bp.grid.x or s.y >= bp.grid.y or _walk_cells[s.y * bp.grid.x + s.x] == 0:
		return {start: 0.0}   # walkable_point found no walkable cell: none is
	_walk_from(from)
	while _walk_next(INF) >= 0: pass
	var field := {}
	for at in _walk_m.size():
		if _walk_m[at] < INF: field[bp.grid_origin + Vector2i(at % bp.grid.x, at / bp.grid.x)] = _walk_m[at]
	return field

## C-368: walk_field's search, kept to go on with. A tap on the water worked out the whole field in its frame (through
## bp's mask and Vector2i keys: on the desktop ~25 ms, on a phone 110–340 ms, V-1325). Here it runs on the grid's flat
## walkable cells and packed arrays, the same search in the same order (so the same metres to the last bit), only as far
## as a tap needs (cast_plan), and goes on from there at the next tap from the same cell. Starts it over from `from`'s
## cell unless it is already from there.
func _walk_from(from: Vector3) -> void:
	var start := bp.world_to_cell(walkable_point(from))
	if start == _walk_start and not _walk_m.is_empty(): return
	var gx := bp.grid.x
	var s := start - bp.grid_origin
	_walk_start = start
	_walk_m = PackedFloat64Array()
	_walk_m.resize(gx * bp.grid.y)
	_walk_m.fill(INF)
	_walk_heap_m = PackedFloat64Array()
	_walk_heap_c = PackedInt32Array()
	_walk_reached = PackedInt32Array()
	if s.x < 0 or s.y < 0 or s.x >= gx or s.y >= bp.grid.y or _walk_cells[s.y * gx + s.x] == 0: return   # nothing walks
	_walk_m[s.y * gx + s.x] = 0.0
	_walk_heap_m.append(0.0)
	_walk_heap_c.append(s.y * gx + s.x)

## C-368: settles cells of the search nearest first (their metres are then final) up to the next spot (_spot_at), which
## joins _walk_reached and whose cell index it returns; -1 once every cell left is farther than `limit` metres, or none is
## left.
func _walk_next(limit: float) -> int:
	var gx := bp.grid.x
	var gy := bp.grid.y
	while not _walk_heap_m.is_empty() and _walk_heap_m[0] <= limit:
		# Pop the nearest (as a binary heap: the last item sifted down from the top).
		var d := _walk_heap_m[0]
		var c := _walk_heap_c[0]
		var last_d := _walk_heap_m[_walk_heap_m.size() - 1]
		var last_c := _walk_heap_c[_walk_heap_c.size() - 1]
		_walk_heap_m.resize(_walk_heap_m.size() - 1)
		_walk_heap_c.resize(_walk_heap_c.size() - 1)
		var n := _walk_heap_m.size()
		if n > 0:
			var i := 0
			while true:
				var child := 2 * i + 1
				if child >= n: break
				if child + 1 < n and _walk_heap_m[child + 1] < _walk_heap_m[child]: child += 1
				if _walk_heap_m[child] >= last_d: break
				_walk_heap_m[i] = _walk_heap_m[child]
				_walk_heap_c[i] = _walk_heap_c[child]
				i = child
			_walk_heap_m[i] = last_d
			_walk_heap_c[i] = last_c
		if d > _walk_m[c]: continue
		var cx := c % gx
		var cy := c / gx
		for step: Vector2i in WALK_STEPS:
			var nx := cx + step.x
			var ny := cy + step.y
			if nx < 0 or ny < 0 or nx >= gx or ny >= gy or _walk_cells[ny * gx + nx] == 0: continue
			var diagonal := step.x != 0 and step.y != 0
			if diagonal and (_walk_cells[cy * gx + nx] == 0 or _walk_cells[ny * gx + cx] == 0): continue
			var nd := d + CELL_M * (DIAGONAL if diagonal else 1.0)
			var at := ny * gx + nx
			if nd < _walk_m[at]:
				_walk_m[at] = nd
				# Push (sifted up while its parent is farther).
				_walk_heap_m.append(nd)
				_walk_heap_c.append(at)
				var i := _walk_heap_m.size() - 1
				while i > 0:
					var up := (i - 1) / 2
					if _walk_heap_m[up] <= nd: break
					_walk_heap_m[i] = _walk_heap_m[up]
					_walk_heap_c[i] = _walk_heap_c[up]
					i = up
				_walk_heap_m[i] = nd
				_walk_heap_c[i] = at
		if not _spot_at.is_empty() and _spot_at[c] >= 0:
			_walk_reached.append(c)
			return c
	return -1

## Where to stand and where the line lands for a tap on the water at `tap` (x/z on the water), walking from `from` (the
## player): the spot that fishes nearest to walk to (plus tap_weight × its distance to the tap), the line toward the
## tap when it lies in front (MIN_CAST_M–MAX_CAST_M out, kept on the water), else straight out to the nearest water.
## {origin, target, spot: [x, z]}; {} when no spot casts. `bay`: the tap is on water outside water_polygon that one sees
## (C-341, _on_bay); never under the deck.
## C-368: the spots ranked as before (walk + tap_weight × distance to the tap, then x, then z), the first whose line lands,
## but without ranking them all: the walk search settles cells nearest first, so once every cell left is farther than
## the best spot so far, no spot left can come before it (tap_weight ≥ 0). The same plan as ranking every spot.
func cast_plan(tap: Vector3, from := Vector3.INF, bay := false) -> Dictionary:
	if not castable(tap, bay): return {}
	var t := Vector2(tap.x, tap.z)
	var rule := pier_rules()
	var spots := fish_spots()
	var weight := float(rule.tap_weight)
	var open: Variant = _open_spots()   # SEN-C-796: only the fishing spots open to this save
	_walk_from(from if from.is_finite() else actor.position)
	var tried := {}   # spot index → its line did not land
	var best := -1
	var best_v := INF
	var seen := 0
	while true:
		for k in range(seen, _walk_reached.size()):
			var c := _walk_reached[k]
			var at: Vector2 = spots[_spot_at[c]]
			var v := _walk_m[c] + weight * at.distance_to(t)
			if tried.has(c) or not _open_at(open, at): continue
			if best < 0 or v < best_v or (v == best_v and _before(at, spots[_spot_at[best]])):
				best = c
				best_v = v
		seen = _walk_reached.size()
		var more := not _walk_heap_m.is_empty() and (weight < 0.0 or best < 0 or _walk_heap_m[0] <= best_v)
		if more:
			_walk_next(INF if weight < 0.0 or best < 0 else best_v)
			continue
		if best < 0: return {}
		var at: Vector2 = spots[_spot_at[best]]
		var land := _landing(at, t, rule)
		if land.is_finite():
			return {"origin": Vector3(at.x, 0, at.y), "target": Vector3(land.x, water_y, land.y), "spot": [at.x, at.y]}
		tried[best] = true
		best = -1
		best_v = INF
		seen = 0
	return {}

## SEN-C-796: the spots open to this save ({id: true}); null when every point is (no spots in the rules, or no save yet:
## the server then says).
func _open_spots() -> Variant:
	var f: Dictionary = ParcelFarm.rules().get("fishing", {})
	if not f.has("spots") or farm.is_empty(): return null
	var level := Skills.level(ParcelFarm.rules(), farm, "fishing")
	var rod := str(Fishing.best_rod(f, farm.get("bag", {})).get("id", ""))
	var out := {}
	for sp: Dictionary in f.spots:
		if Fishing.spot_lack(f, sp, level, rod).is_empty(): out[sp.id] = true
	return out

func _open_at(open: Variant, at: Vector2) -> bool:
	return open == null or (open as Dictionary).has(Fishing.spot_at(ParcelFarm.rules().fishing, [at.x, at.y]).get("id", ""))

## C-382: whether a tap on the water at `tap` is one cast_plan plans from (not the spots yet): on water_polygon, or on
## the bay one sees (`bay`) off the deck.
func castable(tap: Vector3, bay := false) -> bool:
	var t := Vector2(tap.x, tap.z)
	return Geometry2D.is_point_in_polygon(t, water_polygon) or (bay and not Geometry2D.is_point_in_polygon(t, walk_polygon))

## C-368: whether spot `a` ranks before spot `b` at the same metres (x, then z).
static func _before(a: Vector2, b: Vector2) -> bool:
	return a.x < b.x or (a.x == b.x and a.y < b.y)

## Where a line from `at` lands for a tap at `t`: toward the tap when it is in front (within 90° of the way out to the
## nearest water), else straight out; MIN_CAST_M–MAX_CAST_M out, backed toward the edge until on the water off the deck.
## INF when neither lands.
func _landing(at: Vector2, t: Vector2, rule: Dictionary) -> Vector2:
	var out := _nearest_water(at, rule.water_polygon) - at
	if out.length() < 0.01: return Vector2.INF
	out = out.normalized()
	var toward := (t - at).normalized() if t.distance_to(at) > 0.01 else Vector2.ZERO
	var dirs := [toward, out] if toward.dot(out) > 0.0 else [out]
	for dir: Vector2 in dirs:
		var reach := clampf(t.distance_to(at), MIN_CAST_M, MAX_CAST_M) if dir == toward else MIN_CAST_M + 1.0
		while reach >= 0.6:
			var land := at + dir * reach
			if Geometry2D.is_point_in_polygon(land, water_polygon) and not Geometry2D.is_point_in_polygon(land, walk_polygon): return land
			reach -= 0.25
	return Vector2.INF

static func _nearest_water(at: Vector2, poly: Array) -> Vector2:
	var best := Vector2.INF
	for i in poly.size():
		var a := Vector2(float(poly[i - 1][0]), float(poly[i - 1][1]))
		var b := Vector2(float(poly[i][0]), float(poly[i][1]))
		var q := Geometry2D.get_closest_point_to_segment(at, a, b)
		if best == Vector2.INF or q.distance_squared_to(at) < best.distance_squared_to(at): best = q
	return best

## Walks the player to `p` on the deck (the nearest walkable point); false when there is no way.
func walk_to(p: Vector3) -> bool:
	return actor.mover.set_target_position(walkable_point(p))

func _process(dt: float) -> void:
	if _spots_task >= 0 and WorkerThreadPool.is_task_completed(_spots_task): _take_spots()
	if not _settled and not farm.is_empty() and not (_reading or busy):
		# C-368 (V-1325): the kit's shaders are built after the way in, not in its frames: on a phone's first run (no
		# driver cache yet) they took 1.2 s there under GL Compatibility.
		_settled = true
		if is_instance_valid(kit_warm) and not kit_hot: kit_warm.start()   # the next cast's presentation once it is done (_kit_warmed)
		elif not is_instance_valid(next_view) and not is_instance_valid(view): _next_view_in = NEXT_VIEW_FRAMES
	if _next_view_in > 0: _next_view_in -= 1
	elif _next_view_in == 0 and not is_instance_valid(view) and not is_instance_valid(next_view) and not _leaving and not _opening:
		_next_view_in = -1
		_prebuild_view()
	_refresh_phone()
	if _suspended or actor == null: return
	if traps_facility != null:
		if traps_facility.spot == Vector3.ZERO: traps_facility.spot = walkable_point(entrance + PierTraps.SPOT)
		traps_facility.refresh(actor.position, not is_instance_valid(view) and not _leaving and not _opening and traps_panel == null and _hud.visible,
			ParcelFarm.rules(), farm, server_now())
	if not tap_waiting.is_empty() and _spots_ready and not busy:
		var tap := tap_waiting
		tap_waiting = {}
		if not (_leaving or _opening or is_instance_valid(view)) and not _cast_toward(tap.water, tap.bay) and tap.double:
			p0_recenter()
	_refresh_energy()
	if not is_instance_valid(view):
		actor.set_input(_joy)
	actor.step(dt)
	crowd.step(dt, actor.position)
	player_tags.step(crowd, cam, Callable())
	spot_tags.step(pier, cam, is_instance_valid(view) or (panel != null and panel.visible))   # SEN-C-796
	if emotes.ring_open and not can_emote(): emotes.close_ring()
	emotes.step(dt, Emotes.head_of(actor.screen_box(cam)))
	if chat:
		chat.self_head = Emotes.head_of(actor.screen_box(cam))
		_fold_chat()
	_place_bait()
	if online: online.spawn_at = Vector2(actor.position.x, actor.position.z)   # a rejoin (reconnect, resume) puts us where we are
	_tell_line(dt)
	if tackle_key != null:
		tackle_key.refresh(actor.position, not farm.is_empty() and not _leaving and not _opening and not is_instance_valid(view)
			and not stall_open() and not (safety != null and bool(safety.call(&"is_open")))
			and not (phone_key != null and phone_key.phone_open()))
	if _stall_walk and not actor.mover.is_moving():
		_stall_walk = false
		if _near_stall(): _open_stall()
	if not plan.is_empty() and not actor.mover.is_moving():
		var at := Vector2(actor.position.x, actor.position.z)
		var want := Vector2(plan.origin.x, plan.origin.z)
		if at.distance_to(want) <= ARRIVE_M + CELL_M: _begin_fishing()
		else: plan = {}
	if _pinch.step(dt): _set_zoom(_pinch.value)
	if is_instance_valid(view) and panel.visible: _frame_fishing(dt)
	else: _follow(dt)
	_place_camera()
	if is_instance_valid(view) and panel.visible: panel.player_rect = actor.screen_box(cam)   # the gauge keeps off the player
	_refresh_wait()

## Walking: the player kept in the safe box, the view easing back onto them when still. After fishing (C-348) the view
## holds until the player walks, and the safe box then brings them back eased rather than at a jump.
func _follow(dt: float) -> void:
	var size := get_viewport().get_visible_rect().size
	var safe := Rect2(size * Vector2(0.23, 0.26), size * Vector2(0.54, 0.48))
	var still := _joy.is_zero_approx() and not actor.mover.is_moving()
	if _parked:
		if still: return
		_parked = false
		_settling = true
	var shift := CameraRules.follow_shift(cam, actor.position, safe)
	if _settling:
		_focus += shift * (1.0 - exp(-dt * FISH_EASE))
		_settling = shift.length() > 0.01
	else:
		_focus += shift
	if still: _focus = _focus.lerp(actor.position, minf(dt * 2.8, 1.0))

# ---------------------------------------------------------------- fishing camera (C-348)
## Whether the scene takes gestures while fishing: the panel is open and not reeling.
func fishing_look() -> bool:
	return is_instance_valid(view) and panel.visible and panel.phase not in REEL_PHASES

func _frame_fishing(dt: float) -> void:
	var phase: String = panel.phase
	if phase != _fish_phase:
		if phase in REEL_PHASES and _fish_phase not in REEL_PHASES:
			# The reel: no gestures (one under way ends) and the float framed again.
			_pad.cancel()
			_look = false
			_frame_ease = FISH_EASE
		elif phase == "hook" and _look and not panel.view_band().has_point(cam.unproject_position(panel.landing)):
			_look = false
			_frame_ease = BITE_EASE
		_fish_phase = phase
	if not _look:
		_focus = _focus.lerp(fishing_focus(), 1.0 - exp(-dt * _frame_ease))
	elif not _dragging and not _pinch.is_held():
		var back := _look_back()
		if back != Vector3.ZERO: _focus += back * (1.0 - exp(-dt * LOOK_SPRING))

## The focus that frames the player and the float (P0's fishing_focus, through this camera): their midpoint in the middle
## of the panel's band, the float FLOAT_ROOM px in from the side the reel gauge takes and FLOAT_EDGE from the other.
## C-841: in every phase, the reel too, it frames where the line landed, so the view holds still while the float swings
## (it followed the swing, the presentation's bobber_position, and shook with it); the far side leaves the swing's
## reach (FishingPresentation.FX_SWAY_M) on top of FLOAT_EDGE, the gauge's side has FLOAT_ROOM.
func fishing_focus() -> Vector3:
	_place_camera()
	var width := get_viewport().get_visible_rect().size.x
	var band: Rect2 = panel.view_band()
	var bob: Vector3 = panel.landing
	var mid := (actor.position + bob) * 0.5
	var at := cam.unproject_position(mid)
	var d := band.get_center() - at
	var float_x := cam.unproject_position(bob).x + d.x
	var body := actor.screen_box(cam)
	body.position += d
	var edge := FLOAT_EDGE + FishingPresentation.FX_SWAY_M * width / cam.size   # ortho, KEEP_WIDTH: px per metre
	var lo := edge
	var hi := width - edge
	if P0FishingPanel.gauge_side(float_x, body, width) > 0: hi = width - FLOAT_ROOM
	else: lo = FLOAT_ROOM
	d.x += clampf(float_x, lo, hi) - float_x
	return _focus + CameraRules.follow_shift(cam, mid, Rect2(at + d, Vector2.ZERO))

## The screen inside which the player or the float must stay while the view is dragged.
func _look_keep() -> Rect2:
	return get_viewport().get_visible_rect().grow(-LOOK_KEEP_PX)

## How far (px) the nearer of the player and the float lies outside _look_keep(); 0 when either is inside.
func _look_out() -> float:
	var keep := _look_keep()
	var out := INF
	for p in [actor.position + Vector3.UP * 0.9, panel.landing]:
		var s := cam.unproject_position(p)
		out = minf(out, (s - s.clamp(keep.position, keep.end)).length())
	return out

## The focus shift that brings the nearer of the player and the float back inside _look_keep() (zero when one is in).
func _look_back() -> Vector3:
	if _look_out() <= 0.0: return Vector3.ZERO
	var keep := _look_keep()
	var best := Vector3.ZERO
	for p in [actor.position + Vector3.UP * 0.9, panel.landing]:
		var s := CameraRules.follow_shift(cam, p, keep)
		if best == Vector3.ZERO or s.length() < best.length(): best = s
	return best

## A finger dragging the view from screen point `from` to `to`: the ground under it follows. Past the point where neither
## the player nor the float is on the screen, it moves LOOK_GIVE as far (it springs back once the finger lifts).
func look_drag(from: Vector2, to: Vector2) -> void:
	if not fishing_look(): return
	_look = true
	_dragging = true
	var shift := ElasticZoom.shift(ElasticZoom.ground_at(cam, from), ElasticZoom.ground_at(cam, to))
	var was := _focus
	var out := _look_out()
	_focus = was + shift
	_place_camera()
	if _look_out() > maxf(out, 0.0) + 0.01:
		_focus = was + shift * LOOK_GIVE
		_place_camera()

func look_release() -> void:
	_dragging = false

## The double tap while fishing: frame the player and the float again.
func look_frame() -> void:
	_look = false
	_frame_ease = FISH_EASE

func _place_camera() -> void:
	# The pinch's zoom is > 1 closer (ElasticZoom.value): fingers apart bring the deck closer, as on the farm and in the
	# room (C-296: it was multiplied in, the other way round).
	cam.size = view_size(_normal_size, _zoom)
	CameraRules.place(cam, _focus)
	CameraRules.fit_ground_depth(cam, water_y - 0.5, 5.0)

## While fishing (C-348) the zoom keeps the ground under the pinch's centre still (ScenePan's focal pinch, as the P0 pond);
## walking, the safe box follows the player anyway.
func _set_zoom(z: float) -> void:
	var before = ElasticZoom.ground_at(cam, _zoom_at) if _look and fishing_look() else null
	_zoom = z
	if before == null: return
	_place_camera()
	_focus += ElasticZoom.shift(before, ElasticZoom.ground_at(cam, _zoom_at))
	_place_camera()

## The camera's size at a pinch zoom (ElasticZoom.value, > 1 closer): smaller as the zoom grows.
static func view_size(normal: float, zoom: float) -> float:
	return normal / maxf(zoom, 0.01)

# ---------------------------------------------------------------- input
func p0_joystick(v: Vector2) -> void:
	_joy = v
	if not v.is_zero_approx():
		_stall_walk = false   # SEN-C-778: walking away drops the way to the stall
		plan = {}
		tap_waiting = {}
		_drop_wait()

## A pinch step; while fishing, about `at` (its centre on the screen; the screen's middle when INF).
func p0_zoom(f: float, at := Vector2.INF) -> void:
	if is_instance_valid(view) and panel.visible:
		if not fishing_look(): return   # the reel takes no pinch (C-348)
		_look = true
		_zoom_at = at if at.is_finite() else get_viewport().get_visible_rect().get_center()
	_pinch.pinch(f)
	_set_zoom(_pinch.value)

func p0_zoom_end() -> void: _pinch.release()

## A double tap: on the player walking; on the player and the float while fishing (C-348).
func p0_recenter() -> void:
	if is_instance_valid(view) and panel.visible:
		look_frame()
		return
	_parked = false
	_focus = actor.position

## A screen point on a horizontal plane at height y (the deck 0, the water water_y); INF when the ray misses.
func ground_at(screen: Vector2, y: float) -> Vector3:
	var from := cam.project_ray_origin(screen)
	var dir := cam.project_ray_normal(screen)
	if absf(dir.y) < 0.0001: return Vector3.INF
	var t := (y - from.y) / dir.y
	return from + dir * t if t > 0.0 else Vector3.INF

## C-394: a scene tap that was on the player's own figure (parcel_emotes.gd self_tap: down at `start`, up at `end`, held
## `held_ms`) while they may emote opens the ring over the head; true when it did (the tap goes nowhere else).
## C-733: not when the tap is on another player first (their name tag, or their figure in front of the player's own,
## room_safety.gd other_first, as Washington Square's): then tap_scene opens their name card.
func emote_tap(start: Vector2, end: Vector2, held_ms: int) -> bool:
	if not can_emote() or emotes.ring_open: return false
	var box := actor.screen_box(cam)
	if not Emotes.self_tap(box, start, end, held_ms): return false
	if safety != null and safety.has_method("other_first") \
			and bool(safety.call("other_first", end, cam.global_position.distance_to(actor.global_position))): return false
	emotes.open_ring(Emotes.head_of(box))
	return true

## Whether the ring may open (D-819 图 3: not walking, fishing or seated): standing on the deck, no cast under way or
## waiting, the pier not being left or covered.
func can_emote() -> bool:
	if _leaving or _opening or _suspended or actor == null or emotes == null: return false
	if is_instance_valid(view) or not plan.is_empty() or not waiting.is_empty() or not tap_waiting.is_empty(): return false
	return actor.state != "move" and not actor.mover.is_moving() and _joy.is_zero_approx()

## The player's own emote went (the ring's key): Wave plays the rig's clip (the others hop in the layer).
func _on_emote(kind: String) -> void:
	if kind == "wave": actor.gesture("emote_wave", OnlineCrowd.EMOTE_WAVE_S)

## A tap: on the deck walks there; on the water walks to its edge point and casts toward it. Returns whether it did.
func tap_scene(screen: Vector2, double := false) -> bool:
	if is_instance_valid(view):   # fishing: a double tap frames the float again (C-348), a tap does nothing
		if double and not _leaving: p0_recenter()
		return false
	if _leaving or busy or _opening: return false
	if safety != null and bool(safety.call("pick", screen)): return true   # SEN-C-330: the name card took the tap
	_stall_walk = false
	# SEN-C-778: the tackle stall's button, strip or the stall itself.
	if tackle_key != null and tackle_key.tap(screen, cam.project_ray_origin(screen), cam.project_ray_normal(screen)): return true
	if traps_facility != null and traps_facility.tap(screen): return true   # SEN-C-777: the fish traps
	tap_waiting = {}
	var deck := ground_at(screen, 0.0)
	if deck.is_finite() and Geometry2D.is_point_in_polygon(Vector2(deck.x, deck.z), walk_polygon):
		plan = {}
		_drop_wait()
		return walk_to(deck)
	var water := ground_at(screen, water_y)
	if water.is_finite() and Time.get_ticks_msec() - _ended_ms < RECAST_GUARD_MS: return false   # C-347: just stowed
	if water.is_finite():
		var inside := Geometry2D.is_point_in_polygon(Vector2(water.x, water.z), water_polygon)
		var bay := not inside and _on_bay(screen, water)
		if not _spots_ready and castable(water, bay):
			tap_waiting = {"water": water, "bay": bay, "double": double}   # C-382: planned once the spots are in (_process)
			return true
		if _cast_toward(water, bay): return true
	if double: p0_recenter()
	return false

## A cast toward the tap on the water at `water` (cast_plan): from here, or walking to its edge point first. Returns
## whether one is under way (or the cast waiting for the read aims there now).
func _cast_toward(water: Vector3, bay: bool) -> bool:
	var p := cast_plan(water, Vector3.INF, bay)
	if p.is_empty(): return false
	# Waiting for the read at this tap's edge point already: the waiting cast goes toward the new tap.
	if not waiting.is_empty() and _stands_at(p.origin):
		waiting = p
		return true
	_drop_wait()
	plan = p
	if Vector2(actor.position.x, actor.position.z).distance_to(Vector2(p.origin.x, p.origin.z)) <= ARRIVE_M:
		_begin_fishing()
		return true
	if walk_to(p.origin): return true
	plan = {}
	return false

# ---------------------------------------------------------------- fishing
## The bait the chip picked, if the bag still has one (else none).
func selected_bait() -> Variant:
	return bait if bait != "" and int(farm.get("bag", {}).get(bait, 0)) > 0 else null

func _begin_fishing() -> void:
	var p := plan
	plan = {}
	if p.is_empty() or is_instance_valid(view) or _opening: return
	if farm.is_empty() or Fishing.fishing_of(farm.get("fishing")).gifted_at == null:
		# The save did not come in on the way in (C-256), or the Starter Rod's gift did not: read again (or wait for the
		# read under way), the spinner over the player meanwhile (C-261), then cast if this wait still stands, the player
		# at its edge point and nothing else begun.
		_wait_id += 1
		var id := _wait_id
		waiting = p
		_waiting_since = Time.get_ticks_msec()
		var ok := await ensure_farm()
		if id != _wait_id: return
		p = waiting
		_drop_wait()
		if not ok or p.is_empty() or _leaving or is_instance_valid(view) or not plan.is_empty(): return
		if not _stands_at(p.origin): return
	fishing_spot = p.get("spot", [])
	actor.stand_still()
	actor.face(p.target)
	actor.lock(true)
	# C-368 (V-1347): the cast opens at the start of the next frame. On the phone the tap's frame planned the cast, set up
	# its presentation and opened the panel, and the frame after drew them all for the first time and sent the cast: one
	# of the two went over 50 ms in a quarter of the casts. Now the tap's frame only plans and turns the player, the next
	# sets up and opens (_open_fishing), the one after draws, and the cast goes out after that (ParcelFishingPanel).
	_opening = true
	get_tree().process_frame.connect(_open_fishing.bind(p), CONNECT_ONE_SHOT)

## C-368 (V-1347): opens the cast _begin_fishing began a frame before: its presentation (the one built ahead, else a new
## one) and the panel, which casts. Not when the pier is leaving or put away (suspend) or a cast is already open: the
## player is let go then.
## Q-619 (C-368#72 ①): while a cold visit's stepped drawing is still under way (in the ~24 frames after ready) the cast
## waits for it, its steps left drawn one a frame, rather than opening with the rest of the kit built in its own frame.
func _open_fishing(p: Dictionary) -> void:
	if _leaving or _suspended or is_instance_valid(view) or not is_inside_tree():
		_opening = false
		if is_instance_valid(actor) and not is_instance_valid(view): actor.lock(false)
		return
	if not kit_hot and is_instance_valid(kit_warm) and not kit_warm.done:
		printerr("C368_KIT_WARM hurry steps_left=%d (the cast opens once they are drawn)" % kit_warm.hurry())
		kit_warm.finished.connect(_open_fishing.bind(p), CONNECT_ONE_SHOT)
		return
	_opening = false
	if is_instance_valid(next_view):
		view = next_view
		next_view = null
		view.visible = true
	else:
		view = _new_view()
		add_child(view)
	_next_view_in = -1
	panel.landing = p.target
	panel.site_id = "aquatic_park"   # the presentation looks for a FishingWater of this name (the bay has none)
	view.configure(panel, actor, actor.rig, cam, [])
	_bait_key.visible = false
	# C-348: the cast frames the player and the float.
	_look = false
	_frame_ease = FISH_EASE
	_fish_phase = ""
	_parked = false
	_settling = false
	_pad.cancel()
	panel.open_parcel(self, p.target, place_name)

## A cast's presentation, its properties set, not yet in the tree. C-368: built from the kit, made whole first (a part
## KitWarm has not drawn yet, or the whole kit when it is not due).
func _new_view() -> FishingPresentation:
	FishingPresentation.complete_kit(fishing_kit, LINE_INK)
	var v := FishingPresentation.new()
	v.close_up = false   # LOCK-24 ①: the walking camera, no side close-up
	v.float_scale = FLOAT_SCALE
	v.line_px = LINE_PX
	v.line_color = LINE_INK
	v.catch_pop = CATCH_POP
	v.water_y = water_y + 0.02
	v.splash_fx = splash_fx
	v.splash_scene = splash_scene
	v.ring_material = ring_material
	v.kit = fishing_kit
	v.splash_water_y = water_y
	v.fx_log = fishing_fx_log
	v.splash_sounds = SPLASH_SOUNDS.duplicate()
	return v

## C-368: builds the next cast's presentation ahead, hidden in the tree (FishingPresentation.prebuild), NEXT_VIEW_FRAMES
## frames after the way in or the last cast's end, so the cast's own frame only sets it up.
func _prebuild_view() -> void:
	next_view = _new_view()
	next_view.name = "NextFishing"
	next_view.visible = false
	add_child(next_view)
	next_view.prebuild()

## C-297: the spot the line goes out from (cast_line's `spot`), null when none is known.
func cast_spot() -> Variant:
	return fishing_spot.duplicate() if fishing_spot.size() == 2 else null

## Whether the player stands at edge point `origin` (within the walk's arrival).
func _stands_at(origin: Vector3) -> bool:
	return Vector2(actor.position.x, actor.position.z).distance_to(Vector2(origin.x, origin.z)) <= ARRIVE_M + CELL_M

## C-261: no cast waits for the read any more (it came in, or the player walked away); the spinner goes.
func _drop_wait() -> void:
	waiting = {}
	_wait_id += 1
	_refresh_wait()

## The pending spinner: over the player's head while a cast waits for the read, after MOTION_PENDING_DELAY_MS (F-08).
func _refresh_wait() -> void:
	if wait_spinner == null: return
	var on := not waiting.is_empty() and Time.get_ticks_msec() - _waiting_since >= UiTokens.MOTION_PENDING_DELAY_MS
	wait_spinner.visible = on
	if not on: return
	var box := actor.screen_box(cam)
	wait_spinner.size = Vector2(UiSpinner.SIDE, UiSpinner.SIDE)
	wait_spinner.position = Vector2(roundf(box.get_center().x - UiSpinner.SIDE * 0.5), roundf(box.position.y - UiTokens.SPACE_S4 - UiSpinner.SIDE))

func _end_fishing() -> void:
	if is_instance_valid(view): view.finish()
	view = null
	# C-348: the view holds where fishing left it until the player walks; a gesture under way ends.
	_parked = true
	_look = false
	_dragging = false
	_pad.cancel()
	_ended_ms = Time.get_ticks_msec()
	if not is_instance_valid(next_view): _next_view_in = NEXT_VIEW_FRAMES
	toast.anchor_above(null)
	if actor: actor.lock(false)
	_refresh_bait()

## C-347: the settled cast's line over the player's head once the panel has stowed (the catch with its fish, or the
## failure line); a reel the server did not take also says why in a toast.
func _float_result(line: Dictionary) -> void:
	if str(line.get("text", "")) == "": return
	var box := actor.screen_box(cam)
	result_float = UiGainFloat.new(str(line.text), UiGainFloat.Tone.ITEM, line.get("icon") as Texture2D)
	result_float.name = "FishingResult"
	result_float.theme = UiKit.theme()
	world_hints.add_child(result_float)
	result_float.play(Vector2(box.get_center().x, box.position.y - FLOAT_ABOVE))
	if str(line.get("refusal", "")) != "": toast.show_toast(str(line.refusal), ToastLayer.Severity.REFUSED)

## The toasts sit above the panel's thumb key while it is open (a panel closed meanwhile leaves them where they are).
func _dock_toast() -> void:
	if panel.visible: toast.anchor_above(panel.toast_dock())

## A tap on the fishing panel's input shield where a toast shows closes the toast (as a tap on the toast does). C-348: until
## the reel the shield hands the scene's gestures to the touch pad (drag the view, pinch, double tap to frame again).
func _on_shield_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed and toast.covers(e.global_position):
		toast.dismiss()
	if fishing_look(): _pad.feed(e)

# ---------------------------------------------------------------- SEN-C-777 fish traps
## The traps' button or strip: the player walks there, then their panel opens over the pier.
func open_traps() -> void:
	if _traps_opening or traps_panel != null or farm.is_empty() or busy: return
	_traps_opening = true
	plan = {}
	_drop_wait()
	var spot: Vector3 = traps_facility.spot
	if Vector2(actor.position.x - spot.x, actor.position.z - spot.z).length() > PierTraps.OPEN_M and walk_to(spot):
		var until := Time.get_ticks_msec() + 8000
		while is_inside_tree() and actor.mover.is_moving() and Time.get_ticks_msec() < until: await get_tree().process_frame
	_traps_opening = false
	if not is_inside_tree() or traps_panel != null or Vector2(actor.position.x - spot.x, actor.position.z - spot.z).length() > PierTraps.OPEN_M + 0.6: return
	traps_panel = TrapsPanel.new(ParcelFarm.rules(), farm, server_now)
	traps_panel.close_requested.connect(close_traps)
	traps_panel.command_requested.connect(trap_command)
	_hud_root.add_child(traps_panel)
	_hud_root.move_child(toast, -1)
	traps_panel.open()

func close_traps() -> void:
	if traps_panel == null: return
	traps_panel.close()
	traps_panel = null

## A trap's Set or Collect; what came into the bag is toasted (`+2 Carp`).
func trap_command(command: Dictionary) -> Dictionary:
	if busy: return {}
	var before: Dictionary = farm.get("bag", {}).duplicate()
	var result := await send([command])
	if not is_inside_tree(): return result
	if not result.get("ok", false):
		toast.show_toast("That didn't work.", ToastLayer.Severity.REFUSED)
		return result
	for id: String in farm.get("bag", {}):
		var got := int(farm.bag[id]) - int(before.get(id, 0))
		if got > 0: toast.show_toast(Copy.MADE % [got, ParcelItems.name_of(id)], ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(id))
	return result

## The parcel save's commands from the pier (the panel's cast, reel and line-in; the first visit's gift).
func send(commands: Array) -> Dictionary:
	if store == null: return {"ok": false, "code": "NETWORK"}
	busy = true
	var result: Dictionary = await store.send(farm_version, commands)
	busy = false
	_adopt(result)
	if not result.get("ok", false) and str(result.get("code", "")) == "VERSION_CONFLICT" and result.has("farm"):
		busy = true
		result = await store.send(farm_version, commands)
		busy = false
		_adopt(result)
	return result

func server_now() -> int: return Time.get_ticks_msec() + server_offset

## The save read again at the bite (C-241): the server gives the cast's tier and seed only from the bite on. An answer
## older than the save already held (a line-in that went through meanwhile) is not taken.
func read_line() -> Dictionary:
	if store == null: return {"ok": false, "code": "NETWORK"}
	var result: Dictionary = await store.read()
	if not is_inside_tree(): return result
	if int(result.get("farm_version", -1)) >= farm_version: _adopt(result)
	return result

func _adopt(result: Dictionary) -> void:
	if result.has("server_time"): server_offset = int(result.server_time) - Time.get_ticks_msec()
	if result.get("farm") is Dictionary:
		var next := ParcelFarm.normalize(result.farm)
		if not next.is_empty():
			# SEN-C-775 (R2): a Fishing level that opens a fish or tackle says so once (`Fishing Lv3 · Perch, Black Bass, Spinner Lure`);
			# SEN-C-797: a level with a gift too (`Fishing Lv2 · +3 Spinner Lure`).
			if not farm.is_empty() and toast != null:
				var names := {}
				for id: String in ParcelFarm.rules().get("fishing", {}).get("fish", {}): names[id] = ParcelItems.name_of(id)
				for id: String in ParcelFarm.rules().get("fishing", {}).get("goods", {}): names[id] = ParcelItems.name_of(id)
				for up: Dictionary in Skills.level_ups(ParcelFarm.rules(), farm, next, names):
					toast.show_toast(Skills.level_up_line(up, ParcelItems.name_of), ToastLayer.Severity.SUCCESS)
			farm = next
			farm_version = int(result.get("farm_version", farm_version))
			if spot_tags != null: spot_tags.refresh(ParcelFarm.rules(), farm)   # SEN-C-796: open or locked for this save
			if phone_key != null: phone_key.show_save(parcel_id, farm, server_now())
			if traps_panel != null: traps_panel.refresh(farm)   # SEN-C-777
	if is_inside_tree():
		_refresh_bait()
		_refresh_energy()

## The save as it stands (no welcome gift; a GET, so reading again changes nothing), tried again after a failure (C-256);
## the first visit then sends `visit_pier` for the Starter Rod, which the save gives once (a second is PIER_GIFTED).
## One read at a time: a call while one runs waits for it. True when the farm is in hand.
func ensure_farm() -> bool:
	if _reading: return await farm_ready
	_reading = true
	var ok := await _load_farm()
	_reading = false
	farm_ready.emit(ok)
	return ok

func _load_farm() -> bool:
	if store == null: return false
	for attempt in READ_TRIES:
		if not farm.is_empty() or not is_inside_tree(): break
		if attempt > 0: await get_tree().create_timer(read_retry_s).timeout
		await _settle()
		if not is_inside_tree(): return false
		var result: Dictionary = await store.read()
		if not is_inside_tree(): return false
		_adopt(result)
	if farm.is_empty():
		if is_inside_tree(): toast.show_toast("Could not reach your farm.", ToastLayer.Severity.REFUSED)
		return false
	if Fishing.fishing_of(farm.get("fishing")).gifted_at == null:
		var gift: Dictionary = await send([{"type": "visit_pier"}])
		if gift.get("ok", false) and is_inside_tree():
			var rod := str(ParcelFarm.rules().fishing.starter_rod)
			toast.show_toast("Received %s ×1" % ParcelItems.name_of(rod), ToastLayer.Severity.SUCCESS, "", 0.0, ParcelItems.icon_of(rod))
	return true

## Waits until CALM_FRAMES frames in a row each came within CALM_FRAME_MS of the last (at most SETTLE_FRAMES frames), so
## a request is not sent into a stalled frame whose real-time gap would use up its timeout before it leaves.
func _settle() -> void:
	var last := Time.get_ticks_msec()
	var calm := 0
	for i in SETTLE_FRAMES:
		if calm >= CALM_FRAMES or not is_inside_tree(): return
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		calm = calm + 1 if now - last <= CALM_FRAME_MS else 0
		last = now

# ---------------------------------------------------------------- bait chip
## The baits the bag holds, in the rules' order.
func baits_in_bag() -> Array:
	var out := []
	for id in ParcelFarm.rules().get("fishing", {}).get("baits", {}):
		if int(farm.get("bag", {}).get(id, 0)) > 0: out.append(id)
	return out

## The chip shows the bait for the next cast and how many are left; a tap picks the next one (none after the last).
func cycle_bait() -> void:
	var have := baits_in_bag()
	if have.is_empty():
		bait = ""
	else:
		var at := have.find(bait)
		bait = have[at + 1] if at + 1 < have.size() else ""
	_refresh_bait()

## C-530: with the chat bar up, the bait chip sits on the pill's row (C-828: at RoomChat.SIDE_KEY_X, right of the dock's
## mic key, where it stood beside C-530's pill); without it, where it always stood.
func _place_bait() -> void:
	if _bait_key == null: return
	var at := Vector2(UiTokens.SIZE_SCREEN_EDGE, -UiTokens.SIZE_SCREEN_EDGE - 120)
	if chat != null and chat.bar.visible:
		var pill: Rect2 = chat.pill_rect()
		var lift := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
		at = Vector2(RoomChat.SIDE_KEY_X - lift, pill.get_center().y - UiTokens.SIZE_TOUCH_MIN * 0.5 - chat.size.y)
	if _bait_key.offset_left == at.x and _bait_key.offset_top == at.y: return
	_bait_key.offset_left = at.x
	_bait_key.offset_top = at.y
	_bait_key.offset_right = at.x + UiTokens.SIZE_TOUCH_MIN
	_bait_key.offset_bottom = at.y + UiTokens.SIZE_TOUCH_MIN

## C-828 (SEN-C-826 §4): fishing (the panel up, from the cast to its result: Wait / Hook / Reel at the foot) folds the
## chat dock to its chip; a bite while typing ends typing so the Hook key shows (the words kept).
func _fold_chat() -> void:
	var fishing := is_instance_valid(view) and panel != null and panel.visible
	chat.fold(fishing)
	if fishing and chat.typing and str(panel.phase) == "hook": chat.end_typing()

func _refresh_bait() -> void:
	if _bait_key == null: return
	var have := baits_in_bag()
	if bait != "" and not have.has(bait): bait = ""
	_bait_key.visible = not have.is_empty() and not is_instance_valid(view) and not (chat != null and chat.typing)
	_bait_key.icon = ParcelItems.icon_of(bait) if bait != "" else P0Logic.icon("hook")
	_bait_key.tooltip_text = ParcelItems.name_of(bait) if bait != "" else "No bait"
	_bait_count.text = "×%d" % int(farm.get("bag", {}).get(bait, 0)) if bait != "" else ""

# ---------------------------------------------------------------- Energy
## The save's Energy now, as the farm's top bar settles it (ParcelFarming.energy_now): {value, max, next_in}; {} unread.
func energy_now() -> Dictionary:
	var rules := ParcelFarm.rules()
	if farm.is_empty() or rules.is_empty(): return {}
	var probe := farm.duplicate()
	var now := server_now()
	var e := ParcelFarm.settle_energy(rules, probe, now)
	return {"value": int(e.value), "max": ParcelFarm.max_energy(rules, probe), "next_in": ParcelFarm.next_tick_in(rules, probe, now)}

## The chip follows the settled value every frame (`+1 in 2:41` ticks between replies); amber short of one cast.
func _refresh_energy() -> void:
	if energy_chip == null: return
	var e := energy_now()
	energy_chip.visible = not e.is_empty()
	energy_chip.get_parent().visible = energy_chip.visible   # C-645: its slot (the gap before it) with it
	if e.is_empty(): return
	var regen := "Full" if e.next_in == null else "+1 in " + P0Logic.duration(float(e.next_in))
	energy_chip.show_energy(int(e.value), int(e.max), regen, int(ParcelFarm.rules().fishing.cast_energy))

# ---------------------------------------------------------------- the room (C-329)
## The others at the pier (in the scene's own metres: the room's are the model's) and their names over the HUD.
func _build_crowd() -> void:
	var c := OnlineCrowd.new()
	c.name = "Crowd"
	c.show_health = false
	# Their floats and lines as this player's own (the walking scale's float and ink line; the bay under the deck).
	c.fishing_style = {"float_scale": FLOAT_SCALE, "line_px": LINE_PX, "line_color": LINE_INK, "catch_pop": CATCH_POP,
		"water_y": water_y + 0.02, "remote_landing_y": water_y + 0.11}
	crowd = c
	add_child(crowd)
	c.download_failed.connect(_download_failed)

## SEN-C-427: a part another player wears could not be downloaded (OnlineCrowd.download_failed); they keep its slot's
## default part and the player stays where they are.
func _download_failed(text: String) -> void:
	if toast != null: toast.show_toast(text, ToastLayer.Severity.REFUSED)

## Wires a room connection to the pier and joins the pier's room where the player stands (null: no room, one player here):
## the crowd, where the player is and what they are doing, and the layer's toast.
func attach_online(o: P0Online) -> void:
	online = o
	if o == null: return
	o.name = "Room"
	o.crowd = crowd
	o.source = func(): return {"position": actor.position, "yaw": atan2(actor.facing().x, actor.facing().z), "action": online_action()}
	add_child(o)
	o.joined.connect(_on_joined)
	emotes.attach(o)
	_attach_safety(o)
	_attach_chat(o)
	o.start(ROOM_ID, Vector2(actor.position.x, actor.position.z))

## Layer 2 and later say so once (P0's toast); a new join (a reconnect too) has no line of ours yet: the one out goes again.
func _on_joined(info: Dictionary) -> void:
	_line_sent = {"phase": "none"}
	_line_left = 0.0
	var said := P0Online.layer_notice(info)
	if said != "": toast.show_toast(said, ToastLayer.Severity.INFO)

## The people pill: this layer's count, the player too, while in the room; hidden otherwise.
func _refresh_people() -> void:
	var n := RoomOnline.people_count(online)
	people_pill.get_parent().visible = n > 0
	people_pill.set_count(n)

## SEN-C-330: Block and Report over the pier's room, as over Washington Square's (parcel_outpost.gd _attach_safety).
func _attach_safety(o: P0Online) -> void:
	if safety != null: return
	var s: Control = RoomSafety.new()
	_hud_root.add_child(s)   # over the scene, the names, the top bar and the keys
	s.safe_bottom = RoomOnline.safe_bottom(get_viewport().get_visible_rect().size.y)   # C-380: its drawers over the gesture bar, as the square's
	s.place_toast(safety_toast_top(), [_top] + ([_voice_row.call("toast_below")] if _voice_row != null else []))   # C-410; SEN-C-542 (3C)
	s.tags = player_tags   # C-565: the name card's tail over the name tag
	s.setup(o, SafetyApi.new(online_client), Entry.PIER.short)
	safety = s
	people_pressed.connect(_open_people)

## C-410 (D-819 figure 2, README §2): the top edge of Block / Report's toast pill (`Blocked Leo`, `Report sent`…), 12
## under the top bar (back, people pill, place chip), as the farm's under its HUD; it stays under the bar if that grows.
func safety_toast_top() -> float:
	return _top.offset_top + _top.get_combined_minimum_size().y + UiTokens.SPACE_S5

func _open_people() -> void:
	if safety != null and safety.has_method("open_people"): safety.call("open_people")

## C-530: the chat bar on this room, its drawer in the safety layer's stack (the place in its title as the people
## drawer's), up to under the top bar with the keyboard up.
func _attach_chat(o: P0Online) -> void:
	if chat == null or safety == null: return
	chat.safe_bottom = RoomOnline.safe_bottom(get_viewport().get_visible_rect().size.y)
	chat.top_limit = safety_toast_top()
	chat.attach(o, safety, Entry.PIER.short, online_client)
	chat.typing_started.connect(_refresh_bait)
	chat.typing_ended.connect(_refresh_bait)

func _close_safety() -> void:
	var s := safety
	safety = null
	if s != null: s.call("close")

## What the room sees the player doing: a line out is fishing_wait, the reel fishing_reel (the others' rigs posed so).
func online_action() -> String:
	if is_instance_valid(view) and panel.visible:
		if panel.phase in REEL_PHASES: return "fishing_reel"
		if panel.phase in ["casting", "waiting", "hook"]: return "fishing_wait"
	return "run" if actor.state == "move" else "idle"

## The line to the room: the panel's phase as it changes (its landing with it), the reel's hold and fish at most every
## LINE_SEND_S, the result with the fish landed, and `none` once the line is in.
func _tell_line(dt: float) -> void:
	_refresh_people()
	if online == null: return
	_line_left -= dt
	var line := line_state()
	if line == _line_sent: return
	var same_phase := str(line.get("phase", "")) == str(_line_sent.get("phase", ""))
	if same_phase and _line_left > 0.0: return
	_line_left = LINE_SEND_S
	_line_sent = line
	online.fish(line)

## The line as the others draw it (P0's pond's shape: OnlineCrowd.fishing_snapshot via the server). A settled cast stays
## told until the player walks or casts again (the panel stows before the others' arc is over); the room takes it in after
## 3 s. A line brought in (Stop) is `none`.
func line_state() -> Dictionary:
	if not is_instance_valid(view) or not panel.visible:
		if str(_line_sent.get("phase", "")) == "result" and actor.state != "move": return _line_sent
		return {"phase": "none"}
	var phase := str(panel.phase)
	if phase in ["ready", "error"]: return {"phase": "none"}
	if phase == "settling": phase = "playing"
	var out := {"phase": phase, "target": [snappedf(panel.landing.x, 0.01), snappedf(panel.landing.z, 0.01)]}
	if phase == "playing":
		out["held"] = bool(panel.held)
		out["fish"] = snappedf(clampf(float(panel.model.get("fish", 0.5)), 0.0, 1.0), 0.05)
	if phase == "result":
		var r: Dictionary = panel.last_result()
		if str(r.get("outcome", "")) == "cancelled": return {"phase": "none"}
		out["outcome"] = "caught" if str(r.get("outcome", "")) == "caught" else "escaped"
		if out.outcome == "caught": out["fish_id"] = str(r.get("fish_id", ""))
	return out

# ---------------------------------------------------------------- leaving
# ---------------------------------------------------------------- the tackle stall (SEN-C-778)
## The tackle stall: the player walks up to its front, then its panel opens over the pier, the save the pier holds drawn
## at once; closing it reads the save again (coins, rods, baits for the bait chip). Not while fishing or leaving.
func open_tackle_stall() -> void:
	if tackle_key == null or stall_open() or _leaving or _opening or is_instance_valid(view) or farm.is_empty(): return
	plan = {}
	tap_waiting = {}
	_drop_wait()
	if _near_stall():
		_open_stall()
		return
	_stall_walk = walk_to(tackle_key.stand_point())
	if not _stall_walk and _near_stall(): _open_stall()

## Whether the player stands within the stall's reach (its strip's).
func _near_stall() -> bool:
	if tackle_key == null: return false
	var front: Vector3 = tackle_key.stand_point()
	return Vector2(actor.position.x - front.x, actor.position.z - front.z).length() <= TackleStall.OPEN_M * 0.5

func _open_stall() -> void:
	if stall_open() or _leaving or _suspended or store == null: return
	_joy = Vector2.ZERO
	stall = Town.open(_hud_root, Town.TACKLE_STALL, store, parcel_id, Town.MET_PATH, farm, farm_version)
	stall.closed.connect(_stall_closed.bind(stall))

func _stall_closed(closed: Control) -> void:
	if stall == closed: stall = null
	if store == null or not is_inside_tree(): return
	var result: Dictionary = await store.read()
	if is_inside_tree() and int(result.get("farm_version", -1)) >= farm_version: _adopt(result)

## SEN-C-778: whether the tackle stall's panel is open over the pier.
func stall_open() -> bool: return is_instance_valid(stall) and not stall.is_queued_for_deletion()

func leave() -> void:
	if _leaving: return
	if is_instance_valid(view) and panel.visible:
		await panel.close()
	_leaving = true
	if chat: chat.close()
	_close_safety()
	if emotes: emotes.close()
	var router := get_node_or_null("/root/AppRouter")
	if router != null and router.top_instance() == self: router.pop_instance()

## C-604: whether the keyboard's walk reaches the deck: in front, not leaving, no layer of the room's open (a drawer, a
## card), not fishing (a drag moves the view then, the stick walks no one).
func keys_reach_world() -> bool:
	return keys_reach_pier() and not _opening and not (is_instance_valid(view) and panel.visible)

## C-604: ... the fishing panel's thumb button (Space / E) and the chat (Enter): in front, no layer of the room's open,
## no phone over the pier (SEN-C-643: its scrim stops a finger, so it stops the keys too).
func keys_reach_pier() -> bool:
	if phone_key != null and phone_key.phone_open(): return false
	if stall_open(): return false   # SEN-C-778: the tackle stall's panel takes the keys
	return not _suspended and not _leaving and not (safety != null and bool(safety.call(&"is_open")))

## Android Back: fishing stops first; otherwise back to the map.
func is_back_navigation_locked() -> bool:
	if _voice_row != null and bool(_voice_row.call("back")): return true   # SEN-C-542: its Friends page or card first
	if phone_key != null and phone_key.close_phone(): return true   # SEN-C-598: the phone first (over the panel too)
	if safety != null and safety.has_method("back") and bool(safety.call("back")): return true   # SEN-C-330's layers
	if emotes != null and emotes.ring_open:   # C-394: the emote ring folds first
		emotes.close_ring()
		return true
	if stall_open():   # SEN-C-778: the tackle stall's panel
		if not stall.step_back(): stall.close()
		return true
	if is_instance_valid(view) and panel.visible:
		panel.close()
		return true
	leave()
	return true

func suspend() -> void:
	_suspended = true
	_stall_walk = false
	if stall_open(): stall.close()   # SEN-C-778: the tackle stall's panel does not wait under another page
	if panel and panel.visible: panel.interrupt()
	if _hud: _hud.hide()
	_refresh_phone()
	if online: online.hold()
	if chat: chat.close()   # C-530: its drawer, lines and bubbles (the room is left meanwhile)
	if safety != null: safety.call("close")   # its drawers and card; the layer stays for the return
	if emotes: emotes.close()

func resume() -> void:
	_suspended = false
	if _hud: _hud.show()
	_refresh_phone()
	cam.make_current()
	if online: online.release()

# ---------------------------------------------------------------- HUD
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "PierHud"
	_hud.layer = 20
	add_child(_hud)
	var root := Control.new()
	root.name = "Root"
	root.theme = UiKit.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(root)
	_hud_root = root
	_pad = TouchPad.new()
	_pad.name = "TouchPad"
	_pad.set("pier", self)
	_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_pad)
	keys = PlayKeys.new()
	keys.name = "PlayKeys"
	keys.world = keys_reach_world
	keys.moved.connect(p0_joystick)
	keys.action.connect(func(down: bool): if panel != null and (not down or keys_reach_pier()): panel.key_press(down))
	keys.chat.connect(func(): if chat != null and keys_reach_pier(): chat.open_typing())
	add_child(keys)
	# C-329: the world hints over the scene (the read's spinner, the catch's line over the head), then the other players'
	# names over them (C-328's NameTags: a name is never under a hint), then the bar, the keys and the toasts.
	# SEN-C-796: the fishing spots' signs lie on the scene, under the hints and the names.
	spot_tags = SpotTags.new()
	spot_tags.setup(ParcelFarm.rules().get("fishing", {}), entrance.y)
	root.add_child(spot_tags)
	world_hints = Control.new()
	world_hints.name = "WorldHints"
	world_hints.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(world_hints)
	if tackle_key != null:   # SEN-C-778: the tackle stall's button and strip, with the world hints, under the names and the bar
		tackle_key.open_requested.connect(open_tackle_stall)
		root.add_child(tackle_key)
	traps_facility = PierTraps.new(self)
	traps_facility.open_requested.connect(open_traps)
	root.add_child(traps_facility)
	if pier != null:   # SEN-C-852: the traps' model on the deck, at their spot
		traps_facility.spot = walkable_point(entrance + PierTraps.SPOT)
		traps_facility.mount(pier, traps_facility.spot)
	player_tags = RoomOnline.NameTags.new()
	root.add_child(player_tags)
	# C-394: the emote bubbles and ring over the names (the ring over every name and bubble), under the bar and the keys.
	emotes = Emotes.Layer.new()
	emotes.tags = player_tags
	emotes.self_rig = actor.rig if actor != null else null
	emotes.emoted.connect(_on_emote)
	root.add_child(emotes)
	# C-530: the chat bar and the line bubbles, over the names and emotes, under the bar, the keys and the safety layer.
	chat = RoomChat.new()
	chat.tags = player_tags
	chat.emotes = emotes
	chat.team = VoiceTeam.service()   # C-828: the dock's mic key
	root.add_child(chat)
	_top = _top_bar()
	root.add_child(_top)
	coins = ParcelCoins.Capsule.new(true)
	root.add_child(coins)
	coins.hang_under(_top)
	# SEN-C-542 (SEN-Q-871 V2, LOCK-06 kept): in a team, the team pill and mic key under the top bar at the right (under
	# SEN-C-623's coins capsule while it shows), on the scene's layer; the pill opens the Friends page over the room.
	_voice_row = VoiceUi.SceneRow.new(VoiceTeam.service(), _top, [coins])
	_voice_row.connect(&"team_pressed", func(): _voice_row.call("open_team"))
	_voice_row.set("key_in_dock", func() -> bool: return chat != null and chat.has_mic())   # C-828: the mic key in the dock
	root.add_child(_voice_row)
	_bait_key = UiGlassButton.new(P0Logic.icon("hook"))
	_bait_key.name = "Bait"
	_bait_key.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_bait_key.position = Vector2(UiTokens.SIZE_SCREEN_EDGE, -UiTokens.SIZE_SCREEN_EDGE - 120)
	_bait_key.pressed.connect(cycle_bait)
	_bait_key.visible = false
	root.add_child(_bait_key)
	_bait_count = UiKit.label("", UiTokens.STYLE_C12_XB, UiTokens.COLOR_TEXT)
	_bait_count.name = "BaitCount"
	_bait_count.position = Vector2(30, 26)
	_bait_key.add_child(_bait_count)
	wait_spinner = UiSpinner.new()
	wait_spinner.name = "ReadWait"
	wait_spinner.visible = false
	world_hints.add_child(wait_spinner)
	toast = ToastLayer.new()
	toast.name = "Toasts"
	root.add_child(toast)
	# SEN-C-598: the phone button on its own layer over the fishing panel's; its tip under the top bar, as the room's pill.
	phone_layer = CanvasLayer.new()
	phone_layer.name = "PhoneLayer"
	phone_layer.layer = PHONE_LAYER
	add_child(phone_layer)
	# C-828 (V-2945): the chat's folded chip on this layer too, over the fishing panel's input shield, so a tap on it while
	# fishing types; it stands where the chat puts it.
	var chip_host := Control.new()
	chip_host.name = "ChatChipHost"
	chip_host.theme = UiKit.theme()
	chip_host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	chip_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phone_layer.add_child(chip_host)
	chat.put_chip_in(chip_host)
	phone_key = PhoneKey.new()
	phone_layer.add_child(phone_key)
	phone_key.place_tip(safety_toast_top(), [_top, coins, _voice_row.call("toast_below")])   # SEN-C-661 coins on the second row; SEN-C-542 (3C) team row
	phone_key.show_arg(phone_arg)

## SEN-C-598: the phone button shows with the pier's HUD and steps aside under the safety layer's drawers and cards (the
## chat drawer among them; SEN-C-656: the chat's terms card too), as the keys under an open drawer.
func _refresh_phone() -> void:
	if phone_layer == null: return
	phone_layer.visible = _hud.visible
	phone_key.visible = not (safety != null and bool(safety.call("is_open"))) and not stall_open()

## The room's top bar (parcel_outpost.gd): a Ø36 glass back and a glass capsule with the place over the city.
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
	back.pressed.connect(leave)
	bar.add_child(back)
	# C-329 (SEN-Q-492 R2): the shared people pill left of the place chip, on its row, PILL_GAP from it (shown with the
	# room); its tap is people_pressed (SEN-C-330's drawer).
	var slot := MarginContainer.new()
	slot.name = "PeopleSlot"
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slot.add_theme_constant_override(&"margin_right", PILL_GAP - UiTokens.SPACE_S3)
	slot.visible = false
	bar.add_child(slot)
	people_pill = RoomOnline.PeoplePill.new()
	people_pill.pressed.connect(func(): people_pressed.emit())
	slot.add_child(people_pill)
	var chip := UiGlassCapsule.new()
	chip.name = "Place"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.text = place_name
	chip.detail = CITY
	chip.label().name = "Title"
	chip.label().theme_type_variation = UiTokens.STYLE_TYPE_LABEL_ON_DARK
	chip.detail_label().name = "City"
	bar.add_child(chip)
	# C-250: the farm's clay Energy capsule (LOCK-06), its links reaching back to the place capsule. C-645: in a slot whose
	# left margin makes the gap the links' reach, so they meet the place's edge instead of running 2 under it.
	var energy_slot := MarginContainer.new()
	energy_slot.name = "EnergySlot"
	energy_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	energy_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	energy_slot.add_theme_constant_override(&"margin_left", ceili(UiEnergyChip.LINK_REACH) - UiTokens.SPACE_S3)
	energy_slot.visible = false
	bar.add_child(energy_slot)
	energy_chip = UiEnergyChip.new(true)
	energy_chip.name = "Energy"
	energy_chip.theme = UiKit.theme()
	energy_chip.visible = false
	energy_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	energy_slot.add_child(energy_chip)
	bar.pre_sort_children.connect(_fit_top)
	return bar

## C-645: while the fishing panel is open its Stop key (X) takes the top row's right end (stop_key_at), so the bar ends
## STOP_SLOT short of the screen's edge: the Energy capsule moves left beside it and the place cuts with … (_fit_top).
## Closed, the bar reaches the edge again.
const STOP_SLOT := UiTokens.SIZE_TOUCH_MIN + UiTokens.SPACE_S3
func _fit_stop_room() -> void:
	if _top == null: return
	_top.offset_right = -UiTokens.SIZE_SCREEN_EDGE - (STOP_SLOT if panel != null and panel.visible else 0)
	_top.queue_sort()   # held at its keys' width (wider than the room) the bar is not resized, so _fit_top would not run

## Where the fishing panel puts its Stop key of `size` (global): at the top row's right end, SIZE_SCREEN_EDGE from the
## screen's side, centred on the row.
func stop_key_at(size: Vector2) -> Vector2:
	var view_w := get_viewport().get_visible_rect().size.x
	return Vector2(view_w - UiTokens.SIZE_SCREEN_EDGE - size.x, _top.offset_top + (_top.get_combined_minimum_size().y - size.y) * 0.5)

## C-633 (SEN-C-622 §4 item 1): the place capsule's two lines take only the room the row leaves them. In the room the
## people pill joins Back, the place and the Energy capsule, 25 wider than a 360 screen together, so a line too long for
## the rest (`Aquatic Park Pier`) cuts with … and the Energy capsule stays whole on the screen; with room both lines show
## whole, as before. Run before each layout of the bar (the pill or the Energy shown or hidden, the count's width, the
## screen's width).
func _fit_top() -> void:
	var chip := _top.get_node_or_null(^"Place") as UiGlassCapsule if _top != null else null
	if chip == null or not chip.is_inside_tree(): return
	var others := 0.0
	var shown := 0
	for child in _top.get_children():
		var c := child as Control
		if c == null or not c.visible: continue
		shown += 1
		if c != chip: others += c.get_combined_minimum_size().x
	var box := chip.get_theme_stylebox(&"panel")
	var sides := box.get_margin(SIDE_LEFT) + box.get_margin(SIDE_RIGHT) if box != null else 0.0
	# The bar's room between its anchors, not its size, which grows to whatever its keys ask.
	var width := _top.get_parent_area_size().x * (_top.anchor_right - _top.anchor_left) - _top.offset_left + _top.offset_right
	var room := maxf(0.0, width - others - _top.get_theme_constant(&"separation") * (shown - 1) - sides)
	for l: Label in [chip.label(), chip.detail_label()]:
		var whole := l.get_theme_font(&"font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			l.get_theme_font_size(&"font_size")).x
		# C-645: FORCE, as plain TRIM_ELLIPSIS leaves the … off a cut under 6 letters (fishing at 360 with the pill: `Aqua`).
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS_FORCE
		l.custom_minimum_size.x = ceilf(minf(whole, room))

func _safe_top() -> float:
	if not (OS.has_feature("android") or OS.has_feature("ios")) or not is_inside_tree(): return 0.0
	var view_size := get_viewport().get_visible_rect().size
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(), view_size, 0.0).y

## The scene band as the room's (parcel_outpost.gd TouchPad): a press-and-drag is the floating joystick, a short tap
## walks or casts, a double tap recenters, two fingers pinch; GestureArbiter keeps farm-dev's thresholds. C-348: while
## fishing (the panel's input shield feeds it, pier.fishing_look) a drag moves the view instead, no stick drawn.
class TouchPad extends Control:
	var pier: Node
	var arb := GestureArbiter.new(GestureArbiter.Mode.SCENE)
	## The finger's last point in a fishing drag.
	var _drag_at := Vector2.ZERO
	func _ready() -> void: mouse_filter = Control.MOUSE_FILTER_STOP
	func _notification(what: int) -> void:
		if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]: cancel()
	## Ends any gesture under way (the app going away; the fishing reel starting or the panel closing, C-348).
	func cancel() -> void:
		var pinching := arb.is_pinching()
		arb.reset()
		queue_redraw()
		if pier != null:
			pier.p0_joystick(Vector2.ZERO)
			pier.look_release()
			if pinching: pier.p0_zoom_end()
	## An event from the fishing panel's input shield (full screen, as this pad).
	func feed(e: InputEvent) -> void: _gui_input(e)
	func _gui_input(e: InputEvent) -> void:
		if pier == null: return
		var look := is_instance_valid(pier.view)
		if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			pier.p0_zoom(0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1, get_global_transform() * e.position)
			pier.p0_zoom_end()
			return
		for o in arb.feed(e, Time.get_ticks_msec()):
			match o.kind:
				&"joystick_show": _drag_at = o.pos
				&"joystick_move":
					if look:
						pier.look_drag(get_global_transform() * _drag_at, get_global_transform() * arb.position())
						_drag_at = arb.position()
					else:
						pier.p0_joystick(o.vector)
						queue_redraw()
				&"joystick_end":
					if look: pier.look_release()
					else:
						pier.p0_joystick(Vector2.ZERO)
						queue_redraw()
				&"tap":
					var at: Vector2 = get_global_transform() * o.pos
					# C-394: a tap on the player's own figure opens the emote ring (walking or fishing it does not)
					if not look and pier.emote_tap(get_global_transform() * o.start, at, int(o.held)): arb.consume_tap()
					elif pier.tap_scene(at, bool(o.double)): arb.consume_tap()
				&"pinch":
					if look: pier.look_release()
					pier.p0_zoom(o.factor, get_global_transform() * o.center)
				&"pinch_end": pier.p0_zoom_end()
	func _draw() -> void:
		var start := arb.origin()
		var now := arb.position()
		if is_instance_valid(pier) and is_instance_valid(pier.view): return
		if not arb.is_steering() or now.distance_to(start) < GestureArbiter.TAP_SLOP: return
		var radius := arb.stick_radius
		draw_circle(start, radius, Color(1, 1, 1, 0.35))
		draw_arc(start, radius, 0, TAU, 48, Color(0.37, 0.66, 0.35, 0.7), 2.0)
		var k := start + ((now - start).limit_length(radius))
		draw_circle(k, radius * 0.45, Color(0.98, 0.97, 0.94, 0.95))
		draw_circle(k, radius * 0.3, Color(0.5, 0.78, 0.42))
