extends Node3D
## Art scene; with `own_parcel` it also farms the owner's parcel (ParcelFarming, C-34).
## C-391: with `visit` (parcel_visit.gd's view of another player's farm) it shows that farm as its owner sees it, read
## only (ParcelFarming `visiting`: no key, bar, bag, Energy, coins, tasks or cottage door), and joins the farm's room
## (farm_room.gd): the others and the owner walk there, the people pill opens `<owner>'s farm`, a tap on someone opens
## their name card. The room refusing the visitor or ending the visit goes back to the map, which says why.
## C-398: in the farm's room (both sides), a tap on the player's own figure while they stand opens C-394's emote ring
## (farm_room.gd step_emotes / emote_tap; can_emote here); Wave plays the rig's clip for its time, a step ends it.
## SEN-C-598 (design SEN-C-597 D-1630 frame 6; owner SEN-Q-964): visiting, the visitor's own phone button (phone_key.gd) at
## the right, at their farm's height, on their own save as the map last read it; the farm's controls stay hidden.
## C-828 (SEN-C-826, the owner's SEN-Q-1329; LOCK-01 as revised there): in the farm's room (both sides) the room's chat
## dock sits at the bottom left, the row ending at 236 to keep clear of the main key (farm_room.gd step_chat); hidden with
## the names (a page over the farm) and while placing, arranging or in the cottage. The scene row keeps the team pill alone
## while the dock holds the mic key; Enter on a computer's keyboard types (C-604).
## The host owns selection, network, identity, claims and return routing.
signal preview_ready(summary: Dictionary)
signal preview_error(message: String)
signal back_requested
## An approach (C-73) ended: "ok", "unreachable" or "cancelled".
signal approach_finished(result: String)
## The layout's worker task has finished (_off_main).
signal _task_done
## A frame has been drawn since _next_stage asked for one.
signal _stage_drawn

const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const FriendUi = preload("res://scenes/dynamic_farm/friend_ui.gd")
const FriendsService = preload("res://modules/dynamic_farm/parcel_friends.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Fieldkit = preload("res://modules/dynamic_farm/parcel_fieldkit.gd")
const GroundPaint = preload("res://modules/dynamic_farm/parcel_ground_paint.gd")
const Ground = preload("res://modules/dynamic_farm/farm_mesh.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")
const Layout = preload("res://modules/dynamic_farm/farm_layout.gd")
const LayoutJob = preload("res://modules/dynamic_farm/farm_layout_job.gd")
const EdgeDecor = preload("res://modules/dynamic_farm/farm_edge_decor.gd")
const CameraRules = preload("res://modules/farm/farm_camera.gd")
const Cliff = preload("res://modules/dynamic_farm/island_cliff.gd")
const SKY_SHADER = preload("res://modules/dynamic_farm/island_sky.gdshader")
const Controls = preload("res://scenes/dynamic_farm/dynamic_controls.gd")
const MergedAssembler = preload("res://modules/avatar/assembly/assembler_merged.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Art = preload("res://modules/farm/farm_art.gd")
const Placement = preload("res://scenes/dynamic_farm/building_placement.gd")
const Book = preload("res://scenes/dynamic_farm/blueprint_book.gd")
const Thumbs = preload("res://scenes/dynamic_farm/blueprint_thumbs.gd")
const Arrange = preload("res://scenes/dynamic_farm/building_arrange.gd")
## C-392: the owner's side of farm visits (the visitors on the farm, the visit notice, the name card) and the room's id.
const FarmRoom = preload("res://scenes/dynamic_farm/farm_room.gd")
const PhoneKey = preload("res://scenes/dynamic_farm/phone_key.gd")
const RoomOnline = preload("res://modules/dynamic_farm/parcel_room_online.gd")
const SafetyApi = preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const Emotes = preload("res://modules/dynamic_farm/parcel_emotes.gd")
const OnlineCrowd = preload("res://modules/net/online_crowd.gd")
## C-229 (SEN-C-227 README §8; SEN-C-800 the edit mode's Demolish, SEN-C-783 README §9): a demolished building shrinks
## away over DEMOLISH_FADE_MS with dust round its footprint.
const DEMOLISH_FADE_MS := 220.0
## SEN-C-800 (SEN-C-783 README §4): a Save with no answer this long is checked by reading the parcel; a connection lost
## with changes not saved says so once it is back (LOCK-23 draft, PM finalises it on SEN-C-45).
const SAVE_WAIT_MS := 10000
const NOT_SAVED := "Changes not saved"
## SEN-C-795: a building upgraded (`Coop is now Lv2`), and an upgrade that failed for another reason than the save; copy for PM (C-45).
const UPGRADED := "%s is now Lv%d"
const UPGRADE_FAILED := "Couldn't upgrade. Try again."
## The rolled blueprint on the placing chip (LOCK-06, unchanged by C-302).
const BLUEPRINT_ICON := preload("res://assets/ui/v3/hero/hero_blueprints.png")
## The main farm's pop and dust (a Homestead look swapped in), reused for a building just built (C-114).
const Fence = preload("res://scenes/p0/p0_fence.gd")
const HOUSE_DUST_SCALE := 4.0
## Stepping out of a building put down over the player (C-247): rings this far apart, the nearest clear point within
## STEP_OUT_RINGS as before, a point the camera sees them at (body heights STEP_OUT_SEEN_Y, m) first within
## STEP_OUT_SEEN_RINGS.
const STEP_OUT_RING_M := 0.1
const STEP_OUT_RINGS := 40
const STEP_OUT_SEEN_RINGS := 80
const STEP_OUT_SEEN_Y: Array[float] = [0.3, 1.2]
const Farming = preload("res://scenes/dynamic_farm/parcel_farming.gd")
const FarmPath = preload("res://modules/dynamic_farm/farm_path.gd")
const LocalFarmStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RemoteFarmStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const ParcelCoins = preload("res://modules/dynamic_farm/parcel_coins.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
## The profile's script (parcel_profile.gd), as the map's warm-up keeps it (SEN-C-880: a start that loads it here first
## says so, as on the map).
const ProfileWarmup := preload("res://scenes/dynamic_farm/profile_warmup.gd")
## SEN-C-542: the voice team's pill and mic key on the scene's own layer (SEN-Q-871 V2).
const VoiceUi := preload("res://scenes/dynamic_farm/voice_team_ui.gd")
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
## C-224: the cottage's door on the farm and the interior it opens.
const CottageDoor = preload("res://scenes/dynamic_farm/cottage_door.gd")
## SEN-C-777: the processing buildings' and the workbench's buttons and strips (LOCK-07 v2), and their panel.
const WorkshopDoors = preload("res://scenes/dynamic_farm/workshop_doors.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const TownEntry = preload("res://scenes/dynamic_farm/town_entry.gd")
const Visit = preload("res://modules/dynamic_farm/parcel_visit.gd")
const COTTAGE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
## SEN-C-778 (R47; LOCK-17 reconsidered, SEN-Q-1231): the home stall by the cottage and the panel it opens (ParcelTown's
## HOME_STALL: no keeper, no greeting).
const HomeStall = preload("res://scenes/dynamic_farm/home_stall.gd")
const Town = preload("res://scenes/dynamic_farm/parcel_town.gd")
## Over the parcel's own HUD (20) and under the host's loading panel (30, hidden once the parcel is up).
const PROFILE_LAYER := 25
## Development only: keep the own-parcel farm on the device instead of the C-31 server.
const LOCAL_SAVE_SETTING := "sensen/dynamic_farm/local_farm_save"
const SPEED := 3.75
## C-288 (G05): the camera's zoom (its width over the normal view's). Pinching in stops at ZOOM_IN_MIN; pinching out
## goes at least to ZOOM_OUT_NEAR (the limit before C-288) and on until the whole yard (the core cells) fits on the
## screen around the current view's middle, inside YARD_FIT_SIDE_PX at the sides and the top bar or YARD_FIT_BOTTOM_PX
## (whichever is taller) at the top and bottom, never past ZOOM_OUT_CAP.
const ZOOM_IN_MIN := 0.8
const ZOOM_OUT_NEAR := 1.4
const ZOOM_OUT_CAP := 12.0
const YARD_FIT_SIDE_PX := 16.0
const YARD_FIT_BOTTOM_PX := 150.0
## Background cloud drift in screen widths per second; negative drifts left. A group
## crosses a 1080-pixel-wide screen in about 100 s.
const CLOUD_DRIFT := 0.01
## A route is given up when the player gains less than this share of the walking speed for
## ROUTE_STUCK_S (something the route did not expect is in the way).
const ROUTE_STUCK_RATIO := 0.2
const ROUTE_STUCK_S := 0.5
## Standing this close to a cell (centre to centre, in cells) is close enough to work it.
const REACH_CELLS := 1.5
## C-246: where the right wrist grips a herb's stem in `labour_pluck` (measured on the rig at the grip, 0.26–0.57 s):
## this far ahead of the gatherer and this far to their right (m). A pull first steps the gatherer up to stand so.
const PULL_GRIP := Vector2(0.2, 0.14)
## C-683 (C-635's V-2309): the spade's blade comes down a fixed way ahead of the player, inside the cell in front when
## they stand beside it (a cell away, centre to centre), only on its near corner from a cell diagonal to it. Before the
## blade comes down (the clip raises it until 0.20 s, it enters the soil at 0.44 s), the player steps in over this long
## to stand a cell away from the cell's centre, as beside it; the clip, its timing and the facing are unchanged.
const DIG_STEP_S := 0.2
## A dig step shorter than this is not taken (m); the step stays this far inside the cell the player stands on.
const DIG_STEP_MIN := 0.02
const DIG_STEP_EDGE := 0.05
## Samples along the straight step-in checked for open ground (the walk's own collision, never through a prop).
const PULL_STEP_SAMPLES := 16
## Spots tried around a herb's stem (every 15°) for where to stand to pull it (V-858 ①), and how many of the nearest
## open ones may take a grid route when none is reachable in a straight line.
const PULL_STANDS := 24
const PULL_ROUTE_TRIES := 4
## A way round longer than this (m) is not taken for a pull: the herb is pulled from as close as the straight line gets.
const PULL_ROUTE_MAX_M := 3.0
## The pail (C-153's art; C-151 wires it in): the pail in the right hand (BucketGesture, a child of the rig beside its
## Skeleton3D) and its actions, added to the rig's AnimationPlayer as the `pail` library. Fill draws at the well,
## Water pours on one cell. C-606 (SEN-C-603): from a Fill on, the pail stays in hand while it holds water (standing in
## the actions' own carry pose, the arm held so over the run), and is put away once a Water empties it or another labour
## or gesture starts; it grows into the hand and shrinks out of it (PAIL_SHOW_S) instead of popping.
const PAIL_GESTURE = preload("res://assets/dynamic_farm/watering/bucket_gesture.tscn")
## C-632: the pail's and a watered cell's looks drawn unseen while one's own parcel loads (the first Fill and Water
## stood still otherwise).
const PailWarm = preload("res://modules/dynamic_farm/pail_warm.gd")
const PAIL_ACTIONS = preload("res://assets/dynamic_farm/watering/bucket_actions.tres")
const PAIL_LIBRARY := &"pail"
## Labour verbs played with the pail -> their action in PAIL_ACTIONS.
const PAIL_MOTIONS := {"fill": "draw", "water": "pour"}
## C-606: standing with the pail: the carry pose its actions start and end in (C-153), in place of idle.
const PAIL_CARRY := "pail/carry"
## C-606: the bones the carry pose holds over the run (the right arm; its fingers too, CARRY_FINGERS).
const CARRY_ARM := ["Shoulder_R", "Elbow_R", "Wrist_R"]
const CARRY_FINGERS := ["MiddleFinger", "ThumbFinger", "IndexFinger", "RingFinger"]
## C-606: over the run the shoulder turns this much (rad, about its own Y) further out from the body: in the carry pose
## the running knee comes within 0.11 m of the pail's middle (inside its rim); turned out, 0.20 m, as standing (0.21 m).
const CARRY_RUN_OUT := -PI / 18.0
const PAIL_SHOW_S := 0.2
## C-606 (SEN-C-603): the player's clips crossfade over this long (s, AvatarRig.play_motion's blend) instead of cutting,
## and the figure turns at most this fast (rad/s) toward where the player faces instead of snapping round.
const MOTION_BLEND_S := 0.2
const TURN_SPEED := TAU * 2.0
## C-236: C-235's gathering grip (the axe, the pick and a pulled-up herb in the right hand; a child of the rig beside
## its Skeleton3D, like the pail) and its three actions, the rig's `gather` library: labour_chop / labour_break /
## labour_pluck (0.56 / 0.64 / 0.90 s). One plays per hit; the tool shows only while it does.
const GATHER_GRIP = preload("res://assets/dynamic_farm/gathering/GatherGrip.tscn")
const GATHER_ACTIONS = preload("res://assets/dynamic_farm/gathering/gather_actions.tres")
const GatherFx = preload("res://modules/dynamic_farm/gather_fx.gd")
## The grip's tools (GatherGrip's Hand/Grip children), all put away together when a clip ends.
const GRIP_TOOLS := ["Axe", "Pickaxe", "Spade"]
## C-635: a two-handed dig for the parcel only. Flatten reaches labour() as `till`.
const SPADE_ACTIONS = preload("res://assets/dynamic_farm/gathering/spade_actions.tres")
const SPADE_LIBRARY := &"spade"
const SPADE_CLIP := "spade/till"
## The scene gives up loading (its shade masks and the player's look) after this much time in drawn frames (C-168).
## Time with no frames does not count: building the scene in _ready (about 19 s under an emulator's software renderer),
## a lost Android render surface, the app in the background. Counted wall time from _ready, a slow build alone spent it,
## and Retry, building again, failed at its first frame.
const LOAD_LIMIT_S := 15.0
## One frame adds at most this much to the loading time: the first frame after a stall is not seconds of loading.
const LOAD_FRAME_CAP_S := 0.25
## setup's args key (C-289): true lays the parcel out on a worker thread (_off_main); the host sets it.
const STAGED_BUILD := "staged_build"
## setup's args key (C-301, V-1291): a Callable, true while the host's loading layer's frames are slow (a software
## renderer's, dynamic_farm_host.frames_slow). Then the parcel is laid out and comes in on the main thread without
## waiting for frames, as built directly: each frame costs more than it shows there.
const SLOW_FRAMES := "slow_frames"
## Development only (C-289): the layout takes this much longer (ms), standing in for a slow device.
const LAYOUT_DELAY_SETTING := "sensen/dynamic_farm/qa_layout_delay_ms"
## The top bar's second row, the one-line place bar (C-186, C-185 §3.1 B): its drawn height.
const PLACE_ROW_H := float(UiTokens.SIZE_HUD_PLACE_H)
## C-186: ‹ and the task button take 40 wide in the clay row (Ø36 discs, 44 high), so the row keeps in 360.
const HUD_BUTTON_W := 40.0
const PIN_ICON := preload("res://assets/ui/icons/lucide/map-pin.svg")
## C-619 (V-2196): a tap on the farm at most this long (ms) after the last one and this near it (the double tap's
## recentre distance, dynamic_controls) is on what that one was on. Tapping twice in one place while walking, the camera
## following the walk (and that recentre) moves the ground under the finger between the two.
const RETAP_MS := 700
const RETAP_PX := 28.0

var _args := {}
var _data := {}
var _walk: RefCounted
var _ground_paint: GroundPaint
var _placement_grid: Array[Node] = []
var _ground: Node3D
var _props: Node3D
var _plan := {}
var _edge_plan := {}
var _shade: Node
var _actor: Node3D
var _rig: Node3D
var _camera: Camera3D
var _environment: WorldEnvironment
var _clouds: ShaderMaterial
var _cloud_drift := 0.0
var _saved_environment: Environment
var _canvas: CanvasLayer
var _controls: Control
## C-604: a computer's keyboard (an Android emulator's), beside the stick.
var keys: PlayKeys
var _header: HBoxContainer
var _title: Label
var _status: Label
var _coins_capsule: ParcelCoins.Capsule
## The top bar's second row: the parcel's name over its status (C-108).
var _place_chip: PanelContainer
## The HUD avatar (C-H1): the profile (C-108).
var _avatar: UiHudAvatar
## The profile and the pages opened from it, over the parcel (parcel_profile.gd), else null.
var _profile: Control
## SEN-C-542: the voice team's row under the place chip (voice_team_ui.gd SceneRow), shown only in a team.
var _voice_row: Control
var _profile_layer: CanvasLayer
## The profile closed but still fading out (MS-21), else null.
var _profile_leaving: Control
var _coins: Label
var _coins_icon: TextureRect
var _movement := Vector2.ZERO
var _focus := Vector3.ZERO
## C-619: the last tap that went to the farm: {at, ms, cell, from, dir} (RETAP_MS), else empty.
var _last_tap := {}
var _zoom := 1.0
var _normal_size := 7.2
## C-288: the core cells' corners along the camera's right and up axes: Rect2 (x: right, y: up), computed once.
var _yard_span: Variant = null
var _avatar_loaded := false
var _ready_sent := false
var _failed := false
var _back_sent := false
var _suspended := false
## SEN-C-812: the farm's day ambience (C-729's version B, Sfx's table row), looping on the SFX bus under the farm's
## sounds from the moment its music starts until the farm leaves; out while another page covers the farm.
const AMBIENCE := "amb_farm_day_loop"
var ambience: SfxLoop
var _focused := true
var _overview := false
var _started_ms := 0
## Loading time so far in drawn frames (LOAD_LIMIT_S).
var _loading_s := 0.0
## The layout's worker task while it runs (_off_main), else -1, and what it has made (freed if the scene goes first:
## farm_layout_job.orphan).
var _task := -1
var _task_out := []
## _next_stage waits for _process (the next drawn frame).
var _stage_waiting := false
## C-301: _next_stage went straight on once, the host's frames slow (the `frames_slow` mark).
var _unstaged := false
## What the layout made still waiting for its frame (_next_stage), freed if the scene goes first.
var _unplaced := {}
## Parts put in the scene hidden, shown a few a frame from the next stage on (_place), and what they are drawn with
## that has been shown once already (_show_placed).
var _hidden: Array[Node3D] = []
var _shown_looks := {}
## C-300: the layout was started ahead, as soon as the parcel's data was read (farm_layout_job.gd), and taken here.
var ahead := false
var _clip := ""
var _summary := {}
var _hint: Label
var _farming: Node3D
## SEN-C-509: the internal test package's debug coins button (_add_debug_coins); null everywhere else.
const DEBUG_COINS_SETTING := "sensen/dynamic_farm/debug_coins"
const DEBUG_COINS := 1000
var _debug_coins: Button
var _door: Control          # C-224: the cottage's door button
var _stall_key: Control     # SEN-C-778: the home stall's button by the cottage
var _stall: Control         # SEN-C-778: the home stall's panel while it is open (ParcelTown), else null
var _stall_opening := false
var _in_cottage := false    # the cottage is pushed over the farm; reread the save on the way back
var _cottage_opening := false
var _workshops: Control     # SEN-C-777: the processing buildings' buttons (WorkshopDoors)
var _workshop_opening := false
var _facing := Vector3.BACK
# The buildings (C-33 the first house, C-150 any type) on the owner's parcel, through ParcelFarming's save, by
# building id: {node, proxy, wire}; none in the art preview.
var _buildings := {}
## C-302 (SEN-C-294 R1 / R2, owner SEN-Q-462): no Blueprints key; the blueprint book is the bag's Blueprints page
## (ParcelFarming's bag asks blueprint_page()). `_book` is that page while the bag shows it, else null; `_book_scroll`
## where its list was scrolled when it closed for a placement (opened again there on Cancel, D5).
var _book: Control: get = _get_book
var _book_scroll := 0
## SEN-C-648 (C-640 §4, last row): the bag's Items page (BagPages.PAGES) in the opening a Place closed, given back to the
## bag Cancel opens again, so Items is still on that page; "" outside a placement from the book.
var _book_page := ""
var _thumbs: Node
## The dark glass chip under the avatar naming the blueprint being placed (SEN-C-227 README §4 item 2).
var _placing_chip: PanelContainer
var _placing_name: Label
var _placement: Placement
## C-229: the arrange mode while on (building_arrange.gd), else null; the building being moved in the preview, else 0.
var _arrange: Control
var _moving := 0
## SEN-C-800: a demolished building's dashed outline in the edit mode (building id -> its dashes); the connection was lost
## with changes not saved (NOT_SAVED once it is back).
var _demolished_marks := {}
var _unsaved_lost := false
## SEN-C-800: how long a Save waits for its answer before reading the parcel (SAVE_WAIT_MS; tests shorten it).
var save_wait_ms := SAVE_WAIT_MS
## Building id -> ms: the next time the save takes that building's model away it shrinks away (stored).
var _fade_out := {}
var _sending := false
var _paths: RefCounted
## Waypoints of the current approach; the stick cancels it.
var _route: Array[Vector3] = []
var _route_stuck_s := 0.0
## A labour clip is playing; the player holds still until it ends.
var _labour_left := 0.0
## C-683: what is left of the dig's step in (dig_step) and of its time.
var _dig_step := Vector3.ZERO
var _dig_step_left := 0.0
## The Energy card's `Show home` (C-148) holds the camera on the cottage until the player moves.
var _showing_house := false
## The pail in the hand (PAIL_GESTURE), made with the player (C-606: not at the first Fill, a stall then), hidden until
## a Fill or Water; `_carrying` while it is in hand (PAIL_CARRY), `_pail_tween` while it grows in or shrinks away,
## `_carry_arm` the carry pose's arm held over the run ({bone: rotation}, CARRY_ARM, CARRY_RUN_OUT).
var _pail: Node3D
var _carrying := false
var _pail_tween: Tween
var _carry_arm := {}
## C-606: how far (rad) the figure still lags the way the player faces (TURN_SPEED), and the actor's yaw last frame.
var _turn_lag := 0.0
var _turned_yaw = null
## C-236: the gathering grip on the rig (null until the first hit) and the camera's shake: metres, seconds left of it.
var _grip: Node3D
var _shake_m := 0.0
var _shake_left := 0.0
var _shake_s := 0.0
## The farm's room (farm_room.gd) while signed in: C-392 the owner's own visitor room on one's own parcel, C-391 the
## visited farm's room while visiting; null otherwise.
var visits: Node
## SEN-C-598: visiting, the visitor's own phone button (phone_key.gd); null otherwise.
var phone_key: Control
## C-398: Wave's clip still playing (seconds); a step or a labour clip ends it.
var _wave_left := 0.0

func setup(args: Dictionary) -> void:
	_args = args.duplicate(true)

func _ready() -> void:
	_started_ms = Time.get_ticks_msec()
	_mark("ready")
	_build_ui()
	get_viewport().size_changed.connect(_on_viewport_resized)
	if (_args.get("preview_only") != true and _args.get("own_parcel") != true and not visiting()) or not _args.get("farm") is Dictionary:
		_fail("This farm preview could not be opened.")
		return
	_mark("layout")
	# C-300: the data read and laid out together, for the host on a worker thread started as soon as the data was
	# (farm_layout_job.gd), else here.
	var laid: Dictionary = await _off_main(1.0 if bool(_args.get("original_slope_material",false)) else 0.65,
		int(ProjectSettings.get_setting(LAYOUT_DELAY_SETTING, 0)))
	if laid.is_empty() or not laid.get("data") is Dictionary:
		LayoutJob.free_laid(laid)
		_fail("This farm preview could not be opened.")
		return
	_data = laid.data
	if not _data.ok:
		_fail(_data.error)
		return
	if _args.get("dataset") != _data.dataset_version or _args.get("block_id") != _data.block_id:
		LayoutJob.free_laid(laid)
		_fail("The selected farm has changed. Please select it again.")
		return
	_walk = laid.walk
	if not laid.has("plan"):
		_fail("This farm has no safe arrival point.")
		return
	_plan = laid.plan
	if not _plan.ok:
		_fail(_plan.error)
		return
	for mark: Array in laid.marks: load_marks.append(mark)
	_mark("laid")
	var art: Dictionary = laid.art
	var core_art: Dictionary = laid.core_art
	if not art.ok or not core_art.ok:
		LayoutJob.free_laid(laid)
		_fail(str(art.get("error", "")) if not art.ok else str(core_art.get("error", "This farm preview could not be opened.")))
		return
	_setup_world()
	_focus = _walk.position
	_place_camera()
	# The sky's and the sun's first draw, the ground's, then the scenery's, each in frames of their own (_next_stage,
	# _place).
	_unplaced = {"ground": laid.ground, "meadow": laid.meadow, "art": art, "core_art": core_art}
	await _next_stage()
	if _failed:
		LayoutJob.free_laid(laid)
		return
	_mark("ground")
	_ground = laid.ground
	_place(_ground)
	_ground_paint = laid.paint
	for chunk: Dictionary in _ground.get_meta("shade_chunks"):
		for part: MeshInstance3D in chunk.meshes:
			part.material_override.set_shader_parameter("field_mask", _ground_paint.texture)
	_placement_grid = _ground.find_children("CoreGrid_*", "MeshInstance3D", false, false)
	_mark("ground_in")
	_unplaced = {"meadow": laid.meadow, "art": art, "core_art": core_art}
	await _next_stage()
	_unplaced = {}
	if _failed:
		LayoutJob.free_laid(laid)
		return
	_mark("scenery")
	_place(laid.meadow)
	_props = art.root
	_place(_props)
	core_art.root.name = "CoreObstacles"
	_place(core_art.root)
	if _args.get("own_parcel") == true or visiting():
		_farming = Farming.new()
		_farming.name = "ParcelFarming"
		_farming.visiting = visiting()
		add_child(_farming)
	_shade = Shade.new()
	add_child(_shade)
	_shade.setup(_ground,_props,_plan,_data,_walk)
	if bool(_args.get("edge_decor_preview",false)):
		_edge_plan=EdgeDecor.plan(_data,_walk,_plan)
		var edge_art:=Scenery.build(_edge_plan,_walk,_plan.recipe)
		if not edge_art.ok:
			_fail(edge_art.error)
			return
		edge_art.root.name="EdgeDecorPreview"
		add_child(edge_art.root)
	_actor = Node3D.new()
	_actor.name = "PreviewPlayer"
	_actor.position = _walk.position
	add_child(_actor)
	_mark("scenery_in")
	await _next_stage()
	if _failed: return
	var avatar := get_tree().root.get_node_or_null("Avatar")
	if avatar == null or avatar.get("loader") == null:
		_fail("The player appearance service is unavailable.")
		return
	_mark("rig")
	_rig = avatar.create_rig()
	_rig.assembler = MergedAssembler.new()
	_rig.rotation.y = PI
	_rig.config_applied.connect(_on_avatar_ready,CONNECT_ONE_SHOT)
	_rig.part_load_failed.connect(func(_slot,_part,_error): _fail("The player appearance could not be loaded."))
	_actor.add_child(_rig)
	for child in _rig.get_children():
		if child.get_script() == preload("res://modules/avatar/assembly/rig_activity.gd"):
			child.reduced_distance = 50
			child.sleep_distance = 80
	avatar.follow_saved_outfit(_rig)
	_focus = _actor.position
	_place_camera()
	_facing = Vector3(_camera.global_basis.z.x, 0, _camera.global_basis.z.z).normalized()
	_mark("rig_in")
	if _farming != null:
		var store = _args.get("farm_store") if not visiting() else Visit.Store.new(_args.visit)
		if not store is RefCounted or not store.has_method("enter") or not store.has_method("send"):
			var net := get_tree().root.get_node_or_null("Net")
			if bool(ProjectSettings.get_setting(LOCAL_SAVE_SETTING, false)): store = LocalFarmStore.new(_data.block_id)
			else: store = RemoteFarmStore.new(net.client if net != null else null, _data.block_id, _data.dataset_version)
		_paths = FarmPath.new(_walk)
		# C-632: the pail's and a watered cell's looks drawn unseen in front of the camera (no labour on another's farm).
		if not visiting(): _place(PailWarm.make([PAIL_GESTURE, GATHER_GRIP]), _camera)
		# The player's first draw, then the farm's own set-up (its models read on a first entry) in a frame each.
		await _next_stage()
		if _failed: return
		_mark("farming_setup")
		_farming.setup(_data, _walk, {"plan": _plan.core_obstacles, "root": core_art.root, "proxies": core_art.proxies, "recipe": _plan.recipe,
			"drawn": core_art.drawn}, store, _canvas,
			self, {"layout": _plan.layout, "root": _props, "recipe": _plan.recipe, "drawn": art.drawn}, not _staged())
		_mark("farming_in")
		if _staged():
			# Its save asked for now, read while the last frames are drawn (it opens when the scene is up).
			_farming.prefetch_enter()
			# Its controls (their first layout and text) in a frame of their own.
			await _next_stage()
			if _failed: return
			_mark("farming_ui")
			_farming.build_ui(_canvas)
		_hint.hide()
		_farming.state_changed.connect(_on_farm_changed)
		_build_visits(store)
		_add_debug_coins()
		if visiting(): _build_phone_key()
	if _farming != null and not visiting():
		# C-224: the cottage's door (its button and `Cottage` strip) under the farm's own controls.
		_door = CottageDoor.new(self)
		_door.enter_requested.connect(open_cottage)
		_canvas.add_child(_door)
		_canvas.move_child(_door, 0)
		# SEN-C-778: the home stall at the cottage's door, its button beside the door's (both under the farm's controls).
		_stall_key = HomeStall.new(self)
		_stall_key.open_requested.connect(open_home_stall)
		_canvas.add_child(_stall_key)
		_canvas.move_child(_stall_key, 1)
		_workshops = WorkshopDoors.new(self)
		_workshops.open_requested.connect(open_workshop)
		_canvas.add_child(_workshops)
		_canvas.move_child(_workshops, 0)
		# C-148: the parcel's Energy in the top bar, P0's chip just before the coins.
		# C-186 (C-185 §3.1 A, attachment-1820): the clay Energy capsule hangs on the avatar's right.
		_header.add_child(_farming.energy_chip)
		_header.move_child(_farming.energy_chip, _avatar.get_index() + 1)
		# C-107: the task button (C-H3), a clay disc since C-186, just before the coins.
		_header.add_child(_farming.task_button)
		_header.move_child(_farming.task_button, _coins_capsule.get_index())
		UiClay.round_button(_farming.task_button, HUD_BUTTON_W)
		_farming.tip_top = top_bar_bottom() + UiTokens.SPACE_S5
		_farming.bar_bottom = top_bar_bottom()
		_farming.hud_bottom = _header.offset_bottom   # SEN-C-665: the bag keeps the Energy row in view
		# SEN-C-542 (V-2255): the guide bar under the team row while in a team, aside while the invite card is up.
		if _voice_row != null:
			_voice_row.connect(&"shown_changed", _place_guide)
			var team: Node = _voice_row.get("team")
			if team != null: team.connect(&"card_changed", _place_guide)
			_place_guide()
	# C-186 (C-185 §3.1 B, 6 item 1 by the owner's attachment-1820): the address alone; the cell counts were for us.
	_title.text = _data.address if not _data.address.is_empty() else _data.name
	_fit_place_chip()
	_mark("built")
	_summary = {"schema":4,"dataset":_data.dataset_version,"block_id":_data.block_id,
		"core_cells":_data.counts.core,"extension_cells":_data.counts.extension,
		"protected_cells":_data.protected.size(),"reserved_placement_cells":_walk.reserved.size(),
		"art_version":_plan.art_version,"layout_sha256":_plan.layout_sha256,
		"roles":_plan.roles,"instances":art.instances,"batches":art.batches,
		"placed_triangles":art.placed_triangles,"unique_triangles":art.unique_triangles,
		"shadow_budget_rejected":_plan.shadow_budget_rejected,"island_backdrop":true,
		"seed_hex":_data.seed_hex,"generator_version":_data.generator_version,
		"camera":{"pitch":43.0,"yaw":14.5,"keep_width":true},
		"source_origin":[_data.origin.x,_data.origin.y]}
	_summary.core_obstacles = {"roles":_plan.core_obstacles.roles, "instances":core_art.instances,
		"batches":core_art.batches, "placed_triangles":core_art.placed_triangles,
		"layout_sha256":_plan.core_obstacles.layout_sha256}
	_summary.outer = _plan.outer.duplicate()
	_summary.outer.reserved_cells = _walk.reserved.size()
	_summary.bank = _ground.get_meta("bank_metrics",{})
	_summary.slope_material={"clearing_linear_gain":_ground.get_meta("slope_material_linear_gain"),
		"batches":_ground.get_meta("slope_batches")}
	_summary.edge_decor={"enabled":not _edge_plan.is_empty(),"instances":_edge_plan.get("layout",[]).size(),
		"triangles":_edge_plan.get("triangles",0),"batches":_edge_plan.get("batches",0),
		"layout_sha256":_edge_plan.get("layout_sha256",""),"covered_cells":_edge_plan.get("covered_cells",0),
		"perimeter_cells":_edge_plan.get("perimeter_cells",0),"clusters":_edge_plan.get("clusters",[]).size()}

## C-289: the parcel's layout (farm_layout.prepare) on a worker thread for the host (STAGED_BUILD), the main thread
## drawing frames meanwhile, so its loading layer keeps moving; else here and now, the scene built in one frame as before
## (tests and tools building it directly). Under the Compatibility renderer too (C-301, AppRouter.sync_loads). C-300: for
## the host, the layout asked for as soon as its data was read (farm_layout_job.gd), started alongside this scene's load
## once its script was at hand, when there is one; else started now. {} when the work failed. C-301: here and now too
## while the host's frames are slow, unless one started ahead is under way already (waited for): the meshes it makes
## wait there for the main thread's next frame (a Huawei MRR-W39 with frames slowed to 250 ms: 3.3 s on the worker,
## 0.7 s here).
func _off_main(slope_gain: float, delay_ms: int) -> Dictionary:
	if not _staged():
		return Layout.prepare(_args.farm, slope_gain, delay_ms)
	var job = LayoutJob.take(_args.farm, slope_gain, delay_ms)
	if _frames_slow() and (job == null or job.pending()):
		return Layout.prepare(_args.farm, slope_gain, delay_ms)
	ahead = job != null
	# Pending (asked for while this scene loaded, and its watch not yet round): started here, with the script at hand.
	if job != null: LayoutJob.launch(job, Layout)
	else: job = LayoutJob.begin(_args.farm, slope_gain, delay_ms, Layout)
	_task_out = job.out
	_task = job.task
	await _task_done
	var out: Array = _task_out
	_task_out = []
	return out[0] if not out.is_empty() and out[0] is Dictionary else {}

func _staged() -> bool:
	return _args.get(STAGED_BUILD) == true

## C-301: the host's frames are slow (SLOW_FRAMES).
func _frames_slow() -> bool:
	var slow = _args.get(SLOW_FRAMES)
	return slow is Callable and slow.is_valid() and slow.call() == true

## C-289 (W-1001: a phone's first entry stalled seconds after the layout): for the host (_staged), waits for the next
## drawn frame, so the farm's first draw and its set-up each take a frame of their own and the loading layer moves in
## between; else goes straight on (one frame, as before). A scene gone meanwhile is never resumed. C-301: straight on,
## what was placed hidden shown at once, while the host's frames are slow.
func _next_stage() -> void:
	if not _staged(): return
	if _frames_slow():
		if not _unstaged:
			_unstaged = true
			_mark("frames_slow")
		for part in _hidden:
			if is_instance_valid(part): part.visible = true
		_hidden = []
		return
	_stage_waiting = true
	await _stage_drawn
	while not _hidden.is_empty():
		_show_placed()
		_stage_waiting = true
		await _stage_drawn

## C-289 (W-1001 V-1113): puts `node` in the scene; for the host (_staged) its parts are hidden and shown by the next
## stage a few a frame (_show_placed). The first draw of a material is the costly one: while the pipeline cache has
## not got it yet (an install's first entry), 0.15–0.35 s of a tablet's main thread for each, so a frame brings in at
## most one new one. Else (C-301: also while the host's frames are slow) shown at once. Parts hidden of themselves stay
## hidden. Under `parent` when given (C-632: the camera), else this scene.
func _place(node: Node3D, parent: Node = null) -> void:
	(parent if parent != null else self).add_child(node)
	if not _staged() or _frames_slow(): return
	for part in node.get_children():
		if part is Node3D and part.visible:
			part.visible = false
			_hidden.append(part)

## Shows the hidden parts drawn only with what has been shown already, and the first one bringing something new.
func _show_placed() -> void:
	var waiting: Array[Node3D] = []
	var brought := false
	for part in _hidden:
		if not is_instance_valid(part): continue
		var looks := _looks(part)
		var fresh := looks.any(func(look: String) -> bool: return not _shown_looks.has(look))
		if fresh and brought:
			waiting.append(part)
			continue
		if fresh:
			brought = true
			for look in looks: _shown_looks[look] = true
		part.visible = true
	_hidden = waiting

## What `part` is drawn with, as far as its pipelines go: each mesh's kind (instanced or not, casting shadows or not)
## and shader (a ShaderMaterial's) or material.
static func _looks(part: Node3D) -> Array[String]:
	var looks: Array[String] = []
	var drawn: Array = part.find_children("*", "GeometryInstance3D", true, false)
	if part is GeometryInstance3D: drawn.append(part)
	for geometry: GeometryInstance3D in drawn:
		var mesh: Mesh = geometry.multimesh.mesh if geometry is MultiMeshInstance3D and geometry.multimesh != null \
			else geometry.mesh if geometry is MeshInstance3D or geometry is CPUParticles3D \
			else geometry.draw_pass_1 if geometry is GPUParticles3D else null
		var materials: Array = [geometry.material_override]
		if materials[0] == null and mesh != null:
			materials = range(mesh.get_surface_count()).map(func(i: int): return geometry.get_active_material(i) \
				if geometry is MeshInstance3D else mesh.surface_get_material(i))
		for material in materials:
			var source: Object = material.shader if material is ShaderMaterial and material.shader != null else material
			var id := source.get_instance_id() if source != null else 0
			looks.append("%s %d %d" % [geometry.get_class(), id, geometry.cast_shadow])
	return looks

## C-633 (SEN-C-622 §4 item 2): the coins capsule's number, the most exact that fits the room its row leaves (Back, the
## avatar, Energy and the task button keep their places; the capsule's right edge stays 8 from the side): the whole
## number (`1234`, no comma, as before), else short with one decimal (`12.8k`), else short and whole (`12k`, `128k`).
## On a 360 screen one's own parcel fits 4 digits whole; 12850 reached about 358 before. Before the bar is on the
## screen: the whole number up to 9999, one decimal from 10000.
func coins_text(n: int) -> String:
	var options: Array[String] = [str(n)]
	if n >= 1000: options.append_array([short_number(n, true), short_number(n, false)])
	var room := _coins_room()
	if room < 0.0: return options[0] if n < 10000 else options[1]
	var font := _coins.get_theme_font(&"font")
	var font_size := _coins.get_theme_font_size(&"font_size")
	for text in options:
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= room: return text
	return options.back()

## `n` short with k / M / B (n ≥ 1000): one decimal below 100 of the unit when `tenth` (`12.8k`, `12k` for 12000), whole
## from 100 (`128k`); always cut down, never rounded up (99999 is `99.9k` or `99k`, never `100k`).
@warning_ignore("integer_division")
static func short_number(n: int, tenth := true) -> String:
	if n < 1000: return str(n)
	var unit := 1000
	var suffix := "k"
	if n >= 1_000_000_000:
		unit = 1_000_000_000
		suffix = "B"
	elif n >= 1_000_000:
		unit = 1_000_000
		suffix = "M"
	var tenths := n / (unit / 10)
	if not tenth or tenths >= 1000 or tenths % 10 == 0: return "%d%s" % [tenths / 10, suffix]
	return "%d.%d%s" % [tenths / 10, tenths % 10, suffix]

## The width the coins' number may take: the top bar's room between its anchors, less its other shown keys, the gaps
## and the capsule's coin and sides; -1 before the bar is laid out on the screen.
func _coins_room() -> float:
	if _header == null or not _header.is_inside_tree(): return -1.0
	var width := _header.get_parent_area_size().x * (_header.anchor_right - _header.anchor_left) - _header.offset_left \
		+ _header.offset_right
	var shown := 0
	for child in _header.get_children():
		var c := child as Control
		if c == null or not c.visible and c != _coins_capsule: continue
		shown += 1
		if c != _coins_capsule: width -= c.get_combined_minimum_size().x
	width -= _header.get_theme_constant(&"separation") * (shown - 1)
	var box := _coins_capsule.get_theme_stylebox(&"panel")
	width -= box.get_margin(SIDE_LEFT) + box.get_margin(SIDE_RIGHT) if box != null else 0.0
	var row := _coins_icon.get_parent() as HBoxContainer
	return width - _coins_icon.get_combined_minimum_size().x - row.get_theme_constant(&"separation")

## Before the top bar lays out (C-633, V-2185): the shown number's text again for the row as it is now; a roll picks its
## own text on each step.
func _refit_coins() -> void:
	if _coins == null or not _coins.has_meta(&"_coins_shown") or UiMotion.rolling(_coins): return
	var text := coins_text(int(_coins.get_meta(&"_coins_shown")))
	if _coins.text != text: _coins.text = text

## Every save reply (ParcelFarming): the buildings as they stand, the Build key while a blueprint waits.
func _on_farm_changed(farm: Dictionary) -> void:
	if _failed: return
	if visiting():   # C-391: the owner's coins are not shown, nor their blueprints counted
		_sync_buildings(farm)
		_ground_paint.update(farm)
		return
	# MS-03: the number rolls to the new value (rising pops the coin, falling flashes) once the capsule has shown one.
	# C-633: the number it shows is kept apart from its text, which is short (`12.8k`, coins_text) when the whole does not
	# fit; SEN-C-623: the shared capsule (parcel_coins.gd) does both, with this bar's coins_text.
	_coins_capsule.show_coins(int(farm.get("coins", 0)))
	# SEN-C-800: in the edit mode the scene shows the draft on the new save.
	if _arrange != null:
		_arrange.sync_saved()
		_show_layout()
	else:
		_sync_buildings(farm)
		_ground_paint.update(farm)
	# C-644: the blueprint count reads only the bag, the buildings and the level; a reply changing none of them (a
	# Water, a Fill) does not count it again (book_entries and the bar's redraw took about 1 ms on a desktop).
	if _build_key != _build_inputs(farm): _refresh_build()
	if _arrange != null and _placement == null: _arrange.refresh()

## SEN-C-800: what the scene shows: the edit mode's draft (building_arrange.gd draft) while it is on, else the save.
func layout_farm() -> Dictionary:
	if _arrange != null: return _arrange.draft()
	return _farming.farm if _farming != null else {}

## SEN-C-800: the scene, the animals and the ground drawn from layout_farm() again; `gone` shrink away (demolished just
## now); a demolished building's place keeps its dashed outline while the edit mode is on.
func _show_layout(gone: Array = []) -> void:
	if _farming == null: return
	var farm := layout_farm()
	for id: int in gone: _fade_out[id] = DEMOLISH_FADE_MS
	_sync_buildings(farm)
	_ground_paint.update(farm)
	if _farming.livestock != null: _farming.livestock.sync(farm, ParcelFarm.rules(), _farming.server_now())
	var wanted := {}
	if _arrange != null:
		for id: int in _arrange.demolished: wanted[id] = _arrange.spot_of(id)
	for id: int in _demolished_marks.keys():
		if wanted.has(id): continue
		for dash: Node in _demolished_marks[id]: if is_instance_valid(dash): dash.queue_free()
		_demolished_marks.erase(id)
	for id: int in wanted:
		if _demolished_marks.has(id) or (wanted[id] as Dictionary).is_empty(): continue
		var marks := Placement.dashes(_walk, ParcelFarm.building_footprint(wanted[id]))
		for dash in marks:
			dash.name = "DemolishedDash"
			add_child(dash)
		_demolished_marks[id] = marks

## The saved buildings (ParcelFarm.buildings_of), or [] without the owner's farm.
func buildings_state() -> Array:
	return ParcelFarm.buildings_of(_farming.farm) if _farming != null else []

## The blueprint book's cards for the save the farm holds (Book.entries_for: C-228, SEN-C-227 README §3). SEN-C-776: the
## parcel's core cells size its land.
func book_entries() -> Array:
	if _farming == null or _farming.farm.is_empty(): return []
	return Book.entries_for(ParcelFarm.rules(), _farming.farm, _farming.item_name, _farming.item_icon, core_cells())

## SEN-C-795: the Blueprints page's upgrade cards for the save the farm holds (Book.upgrade_entries_for).
func upgrade_entries() -> Array:
	if _farming == null or _farming.farm.is_empty(): return []
	return Book.upgrade_entries_for(ParcelFarm.rules(), _farming.farm, _farming.item_name, _farming.item_icon)

## SEN-C-795 (SEN-C-771 v2 §8 entry 甲): an upgrade card's Upgrade: the bag fades and the arrange mode opens to pick which `type`
## building on this parcel goes to `level`, only those that can having markers (one alone: its card at once). Null when it cannot.
func upgrade_from_book(type: String, level: int) -> Control:
	if _farming == null: return null
	var ids := Arrange.pickable(ParcelFarm.rules(), _farming.farm, type, level)
	if ids.is_empty(): return null
	var mode := begin_arrange()
	if mode == null: return null
	_arrange.pick(level, ids)
	return mode

## SEN-C-795: Upgrade on the picked building's card: upgrade_building through ParcelFarming's save. Done: `Coop is now Lv2`
## and the mode ends. Refused because the save moved on: the card redraws from the save answered (its grey key and tiles say
## it), no toast; anything else `Couldn't upgrade. Try again.`, the card stays.
func _on_upgrade_requested(id: int) -> void:
	if _arrange == null or _sending or _farming.busy: return
	var b: Dictionary = {}
	for x: Dictionary in buildings_state():
		if int(x.id) == id: b = x
	if b.is_empty(): return
	var name_ := str(Building.kind(str(b.type)).get("name", b.type))
	_sending = true
	var reply: Dictionary = await _farming.send({"type": "upgrade_building", "building": id})
	_sending = false
	if not is_inside_tree(): return
	if reply.get("ok", false):
		var now := b.duplicate()
		for x: Dictionary in buildings_state():
			if int(x.id) == id: now = x
		_farming._toast.show_toast(UPGRADED % [name_, int(now.get("level", 1))], ToastLayer.Severity.SUCCESS)
		end_arrange()
		return
	if not str(reply.get("code", "")) in ["NO_BUILDING", "NOT_UPGRADABLE", "BUILDING_MAX_LEVEL", "CONDITION_NOT_MET", "NOT_ENOUGH", "NOT_ENOUGH_COINS"]:
		_farming._toast.show_toast(UPGRADE_FAILED, ToastLayer.Severity.REFUSED)
	if _arrange != null: _arrange.refresh()
	if _arrange != null and _arrange.selected != 0: _arrange.select(_arrange.selected)

## SEN-C-776: the parcel's core cells (its land's cap, ParcelLand), -1 before the parcel is read.
func core_cells() -> int:
	return int(_data.counts.core) if _data is Dictionary and _data.get("counts") is Dictionary else -1

## Blueprints the farm keeps for the rules' building types (SEN-C-776: from the start or claimed, no longer bag items).
func blueprint_count() -> int:
	if _farming == null or _farming.farm.is_empty(): return 0
	var rules := ParcelFarm.rules()
	return rules.get("buildings", {}).keys().filter(func(t: String): return ParcelFarm.blueprint_owned(rules, _farming.farm, t)).size()

## C-302 (SEN-C-294 D2, owner SEN-Q-462): how many blueprints can be placed now (the Bag end's blue disc). SEN-C-776: a
## blueprint is kept for good, so this counts the types the book can place one of now (reason "").
func placeable_count() -> int:
	if _farming == null or _farming.farm.is_empty(): return 0
	return book_entries().filter(func(e: Dictionary): return str(e.reason) == "").size()

## C-302: the Bag end's disc follows the save (the Blueprints key of C-228 is gone, R1); a Build pops it as it lands.
func _refresh_build() -> void:
	if _farming == null: return
	_build_key = _build_inputs(_farming.farm)
	_farming.set_blueprints_ready(placeable_count())

## C-644: what placeable_count reads from a save (besides the rules), as last counted in `_build_key`.
var _build_key = null
static func _build_inputs(farm: Dictionary) -> Array:
	# SEN-C-776: the price (coins), the blueprints kept and the land (tilled cells, steps bought) count too.
	return [farm.get("bag", {}), ParcelFarm.buildings_of(farm), ParcelFarm.farm_level(farm), farm.get("coins", 0),
		farm.get("blueprints_claimed", {}), (farm.get("tilled", []) as Array).size(), farm.get("land_steps", 0)].duplicate(true)

## C-302: the blueprint book as the bag's Blueprints page (ParcelFarming.show_bag_tab asks for it each time it shows):
## today's cards, Place starts that type's placement, Arrange the arrange mode; back from a Cancel its list is scrolled
## where it was.
func blueprint_page() -> Control:
	var page := Book.new(book_entries(), _thumb, not buildings_state().is_empty(), upgrade_entries())
	page.place_requested.connect(place_from_book)
	page.arrange_requested.connect(begin_arrange)
	page.upgrade_requested.connect(upgrade_from_book)
	page.scroll_to(_book_scroll)   # D5: back from Cancel where it was (applied as the list gets its height)
	_book_scroll = 0
	return page

func _get_book() -> Control:
	return _farming.blueprint_page if _farming != null and _farming.bag_open() else null

## Opens the bag on its Blueprints page (C-302; before, the blueprint book's own panel). Null when it cannot open now.
## `page`: the Items page this opening keeps (SEN-C-648: a Cancel's, the page the Place left); "" decides as open_bag.
func open_book(page := "") -> Control:
	if _farming == null or _farming.farm.is_empty() or _placement != null or _arrange != null or _back_sent: return null
	if _farming.bag_open(): _farming.show_bag_tab(Farming.TAB_BLUEPRINTS)
	else: _farming.open_bag("", Farming.TAB_BLUEPRINTS, page)
	return _book

## Closes the bag when it shows the Blueprints page (`into_placement`: the 120 fade into a placement, D5); false when it
## did not.
func close_book(into_placement := false) -> bool:
	if _book == null: return false
	return _farming.close_bag(into_placement)

func book_open() -> bool: return _book != null

## A card's Place: the bag fades (120) and that type's placement starts; its list's scroll and (SEN-C-648) the Items
## page of this opening are kept for Cancel.
func place_from_book(type: String) -> void:
	var page := _book
	if page == null: return
	var at: int = page.scroll.scroll_vertical if page.scroll != null else 0
	var items_page: String = _farming.bag_page
	close_book(true)
	if begin_placement(type):
		_book_scroll = at
		_book_page = items_page

## SEN-C-816: the bag's Animals page's pictures: a house's (the book's) and an animal's (as Scott's Animals sheet draws it).
func house_picture(type: String) -> Texture2D:
	return _thumb(type)

func animal_picture(look: String) -> Texture2D:
	_thumb_node()
	return _thumbs.animal(look, 1.0)   # framed to its bounds: the scale does not show

func _thumb_node() -> void:
	if _thumbs == null:
		_thumbs = Thumbs.new()
		_thumbs.name = "BlueprintThumbs"
		add_child(_thumbs)

## The book's picture of a type (BlueprintThumbs), made on first use.
func _thumb(type: String) -> Texture2D:
	_thumb_node()
	return _thumbs.texture(type, Building.base_of(ParcelFarm.rules().buildings[type]), _walk.cell_m)

## C-181: the first material the type's `materials` (the barn's 20 Timber, 10 Stone) still lacks, as P0's `Need N more
## Timber`; "" when the bag has them all (the key places, and the server takes them with the blueprint).
func build_gap(type: String) -> String:
	if _farming == null or type.is_empty(): return ""
	return Book.gap(ParcelFarm.rules(), _farming.farm, type, _farming.item_name)

func _show_placement_grid(shown: bool) -> void:
	for part: MeshInstance3D in _placement_grid: part.visible = shown

## The preview of `type`'s blueprint (C-228: any card of the book; "" takes the book's first placeable one): false when
## nothing can be placed.
func begin_placement(type := "") -> bool:
	if _farming == null or _placement != null: return false
	if type == "":
		for entry: Dictionary in book_entries():
			if entry.reason == "":
				type = entry.type
				break
	var entry_ok := book_entries().any(func(e): return e.type == type and e.reason == "")
	if not entry_ok: return false
	var base := Building.base_of(ParcelFarm.rules().buildings[type])
	# A press still walking to its cell is given up; one already working finishes under the preview.
	if not _route.is_empty(): _end_route("cancelled")
	_movement = Vector2.ZERO
	_controls.reset()
	_controls.process_mode = Node.PROCESS_MODE_DISABLED
	_farming.held = true
	var obstacles: Dictionary = _farming.obstacle_cells()
	var taken := Building.blocked(obstacles, _farming.farm)
	var walk_blocked := _walk_blocked(obstacles)
	var path: Dictionary = _farming.protected_path()
	var cleared := _cleared()
	var start = Building.start_spot(_data, _walk.cell_at(_actor.position), base, taken, path, walk_blocked, type, obstacles,
		cleared.taken, cleared.walk_blocked)
	_placement = Placement.new()
	_show_placement_grid(true)
	add_child(_placement)
	_placement.setup(type, base, _data, _walk, _camera, _canvas, taken, path, walk_blocked,
		start.at if start != null else _walk.cell_at(_actor.position) - Building.middle(base), cleared,
		start.rotation if start != null else 0)
	_placement.confirmed.connect(_on_place_confirmed)
	_placement.cancelled.connect(cancel_placement)
	_placement.camera_gesture.connect(camera_gesture)
	_placing_name.text = Building.kind(type).name
	_placing_chip.visible = true
	_refresh_build()
	_play("idle")
	_focus = Building.center(_walk, _placement.at, base, _placement.rotation_steps)
	_overview = false
	_place_camera()
	return true

## Cancel or Android Back in the preview (C-228, SEN-C-227 README §4 item 5): the preview ends and the book opens again
## where it was scrolled; C-302 (SEN-C-294 D5): the bag on its Blueprints page. SEN-C-648 (C-640 §4): its Items page is
## the one the Place left in that opening (Fish stays Fish), not All.
func cancel_placement() -> void:
	if _placement == null or _sending: return
	var moving := _moving != 0
	var at := _book_scroll
	var items_page := _book_page
	end_placement()
	_book_scroll = at
	if not moving: open_book(items_page)

## Cells walking cannot use besides a new footprint: solid core obstacles, the buildings standing and reserved cells.
## `farm`: the save to read the buildings from ({} the current one; C-229 a move's, without the building moved).
func _walk_blocked(obstacles: Dictionary, farm := {}) -> Dictionary:
	# C-307: with the yard's refreshed stones, twigs and trees.
	return Building.solid(_plan.core_obstacles.layout, obstacles).merged(_walk.reserved) \
		.merged(ParcelFarm.building_cells(farm if not farm.is_empty() else _farming.farm)).merged(_farming.wild_solid_cells())

## Building.reason's `taken` and `walk_blocked` with every core obstacle cleared (C-175: what clearing would allow).
func _cleared(farm := {}) -> Dictionary:
	var f: Dictionary = farm if not farm.is_empty() else _farming.farm
	return {"taken": Building.blocked({}, f), "walk_blocked": _walk_blocked({}, f)}

## The save without building `id` (C-229: a moved building's own cells are free for it; SEN-C-800: the edit mode's draft).
func _farm_without(id: int) -> Dictionary:
	var farm: Dictionary = layout_farm().duplicate()
	farm.buildings = ParcelFarm.buildings_of(farm).filter(func(b: Dictionary): return int(b.id) != id)
	farm.erase("house")
	return farm

func end_placement() -> void:
	if _placement == null: return
	_placement.queue_free()
	_placement = null
	_book_scroll = 0
	_book_page = ""
	_show_moved(true)
	_moving = 0
	_placing_chip.visible = false
	_show_placement_grid(false)
	_sending = false
	if _arrange != null:
		# C-229: a move's preview ends back in the arrange mode, which still holds the screen.
		_arrange.visible = true
		_arrange.refresh()
	else:
		_farming.held = false
		_controls.process_mode = Node.PROCESS_MODE_INHERIT
		_controls.reset()
	_refresh_build()

## Build: the place_building command through ParcelFarming's save (Q-44); the reply builds it (state_changed).
func _on_place_confirmed(at: Vector2i, rotation_steps: int) -> void:
	if _sending or _farming.busy: return
	_sending = true
	var type := _placement.type
	var before := _buildings.keys()
	var reply: Dictionary = await _farming.send({"type":"place_building", "building":type, "x":at.x, "y":at.y,
		"rotation":rotation_steps})
	_sending = false
	if reply.get("ok", false) and is_inside_tree():
		Sfx.play(Sfx.CONFIRM)   # C-691 (SEN-C-690 U2): the placement's ✓ answered
		for b: Dictionary in buildings_state():
			if not before.has(int(b.id)): _pop(b)
	if not is_inside_tree() or _placement == null: return
	# A refused spot keeps the preview, judged again on the farm the reply brought; anything else ends it.
	if reply.get("ok", false) or str(reply.get("code", "")) not in ["CELL_OCCUPIED", "BUILDING_OVERLAP"]:
		end_placement()
	else:
		var obstacles: Dictionary = _farming.obstacle_cells()
		_placement.retake(Building.blocked(obstacles, _farming.farm), _walk_blocked(obstacles), _cleared())

# ------------------------------------------------------------------ Arrange: the edit mode (C-229, SEN-C-800)

## The book's Arrange (SEN-C-227 README §5; SEN-C-783 README §2 ①): the bag fades (C-302: the book is its Blueprints
## page), the farming UI stays away (key, toggle, quick bar, phone: M-16), every building gets its marker and the bottom
## has one `Done`. The camera and the player stay as they are (R1); one finger on open ground pans, two pinch (the owner on
## SEN-Q-1264). SEN-C-800: what is moved, turned or demolished stays a draft on this phone until Save.
func begin_arrange() -> Control:
	if _arrange != null or _farming == null or _farming.farm.is_empty() or _placement != null or buildings_state().is_empty(): return null
	if _book != null: close_book(true)
	if not _route.is_empty(): _end_route("cancelled")
	_movement = Vector2.ZERO
	_controls.reset()
	_controls.process_mode = Node.PROCESS_MODE_DISABLED
	_farming.held = true
	_play("idle")
	_arrange = Arrange.new(self)
	_arrange.done.connect(end_arrange)
	_arrange.move_requested.connect(begin_move)
	_arrange.save_requested.connect(save_layout)
	_arrange.changed.connect(_show_layout)
	_arrange.upgrade_requested.connect(_on_upgrade_requested)
	_canvas.add_child(_arrange)
	# SEN-C-800 (README §4): the connection lost ends the mode (its changes not saved).
	var room = visits.get("online") if visits != null else null
	if room is P0Online and not (room as P0Online).connection_changed.is_connected(_on_room_connection):
		(room as P0Online).connection_changed.connect(_on_room_connection)
	_refresh_build()
	return _arrange

## Done, Discard (or Back with nothing changed), leaving the page: the markers and the tray go, the farming UI comes back;
## the Bag end's disc shows the new count (it pops when it changed, C-302). SEN-C-800: what was not saved goes with it,
## the scene stands as the save has it. False when the mode was not on.
func end_arrange() -> bool:
	if _arrange == null: return false
	if _placement != null:
		_show_moved(true)
		_moving = 0
		_placement.queue_free()
		_placement = null
		_placing_chip.visible = false
		_show_placement_grid(false)
		_sending = false
	_arrange.queue_free()
	_arrange = null
	_show_layout()
	_farming.held = false
	_controls.process_mode = Node.PROCESS_MODE_INHERIT
	_controls.reset()
	_focus = _actor.position if _actor != null else _focus
	_place_camera()
	_refresh_build()
	return true

func arranging() -> bool: return _arrange != null

## The arrange mode's host calls (building_arrange.gd).
func saved_farm() -> Dictionary: return _farming.farm if _farming != null else {}
func now_ms() -> int: return _farming.server_now()
func thumb(type: String) -> Texture2D: return _thumb(type)
func item_name(id: String) -> String: return _farming.item_name(id)
func item_icon(id: String) -> Texture2D: return _farming.item_icon(id)

## Where building `id`'s marker goes on the screen: over its model's top (or MARKER_LIFT over its middle without
## one), null when that is behind the camera. C-254: the marker keeps off the top bar (LOCK-06): its hit area never
## goes over the bar's bottom, so a building pushed up under the bar keeps its marker just below it, still tappable;
## once the whole building is up behind the bar (or off the screen's top) it has none.
func marker_point(id: int) -> Variant:
	var built: Dictionary = _buildings.get(id, {})
	var b: Dictionary = built.get("state", {})
	if b.is_empty() or _camera == null: return null
	var middle := Building.center(_walk, Building.at_of(b), Building.base_of(b), int(b.rotation))
	var top := middle.y
	# The building's lowest point on the screen (its model's box corners, or its middle without one).
	var low := -INF
	if not _camera.is_position_behind(middle): low = _camera.unproject_position(middle).y
	var node = built.get("node")
	if node is Node3D:
		for mesh: VisualInstance3D in (node as Node3D).find_children("*", "VisualInstance3D", true, false):
			var box := mesh.global_transform * mesh.get_aabb()
			top = maxf(top, box.end.y)
			for i in 8:
				var corner := box.get_endpoint(i)
				if not _camera.is_position_behind(corner): low = maxf(low, _camera.unproject_position(corner).y)
	return _marker_at(Vector3(middle.x, top + Arrange.MARKER_LIFT, middle.z), low)

## SEN-C-800: a demolished building's restore marker, MARKER_LIFT over the middle of where it stood (README §5 ③); null
## when that is behind the camera or up behind the top bar.
func spot_point(b: Dictionary) -> Variant:
	if b.is_empty() or _camera == null: return null
	var middle := Building.center(_walk, Building.at_of(b), Building.base_of(b), int(b.rotation))
	return _marker_at(Vector3(middle.x, Arrange.MARKER_LIFT, middle.z),
		-INF if _camera.is_position_behind(middle) else _camera.unproject_position(middle).y)

## A marker over the scene point `at`, its building's lowest point on the screen `low` (C-254, marker_point).
func _marker_at(at: Vector3, low: float) -> Variant:
	if _camera.is_position_behind(at): return null
	var bar := top_bar_bottom()
	if low < bar: return null
	var point := _camera.unproject_position(at)
	point.y = maxf(point.y, bar + Arrange.MARKER_HIT * 0.5)
	return point

## The building (as the edit mode's draft has it) whose cells are under `screen`, 0 for none.
func building_at_screen(screen: Vector2) -> int:
	if _camera == null: return 0
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(_camera.project_ray_origin(screen), _camera.project_ray_normal(screen))
	if not hit is Vector3: return 0
	var cell: Vector2i = _walk.cell_at(hit)
	for b: Dictionary in ParcelFarm.buildings_of(layout_farm()):
		if ParcelFarm.building_footprint(b).has(cell): return int(b.id)
	return 0

## A drag in the arrange mode: the ground under `from` follows the finger to `to`.
func pan(from: Vector2, to: Vector2) -> void:
	if _camera == null: return
	var plane := Plane(Vector3.UP, 0.0)
	var a = plane.intersects_ray(_camera.project_ray_origin(from), _camera.project_ray_normal(from))
	var b = plane.intersects_ray(_camera.project_ray_origin(to), _camera.project_ray_normal(to))
	if not a is Vector3 or not b is Vector3: return
	_focus += (a as Vector3) - (b as Vector3)
	_overview = false
	_place_camera()

## SEN-C-800 (README §5 ③): why demolished building `id` cannot come back where it stood now, as Building.reason judges a
## spot against the draft (another building put there: `Space taken`); "" when it can.
func restore_reason(id: int) -> String:
	if _arrange == null: return ""
	var b: Dictionary = _arrange.spot_of(id)
	if b.is_empty() or Building.kind(str(b.type)).is_empty(): return ""
	var farm: Dictionary = _arrange.draft()
	var obstacles: Dictionary = _farming.obstacle_cells()
	return Building.reason(_data, Building.at_of(b), Building.base_of(b), int(b.rotation), Building.blocked(obstacles, farm),
		_farming.protected_path(), _walk_blocked(obstacles, farm), str(b.type))

## Move on a building's card (README §2 ③): the card folds and the building's own placement preview starts where the
## draft has it, turned as it is, its own cells free for it; its place when the mode began dashed; `Cancel · Rotate ·
## Move`. SEN-C-800: the other buildings count where the draft has them; a finger off the preview pans.
func begin_move(id: int) -> bool:
	if _arrange == null or _placement != null or _arrange.saving: return false
	var b: Dictionary = _arrange.spot_of(id)
	if b.is_empty() or _arrange.demolished.has(id) or Building.kind(str(b.type)).is_empty(): return false
	var type := str(b.type)
	var base := Building.base_of(b)
	var farm := _farm_without(id)
	var obstacles: Dictionary = _farming.obstacle_cells()
	_arrange.close_card()
	_arrange.visible = false
	_moving = id
	_show_moved(false)
	_placement = Placement.new()
	_placement.confirm_word = Arrange.MOVE
	_placement.origin = ParcelFarm.building_footprint(_arrange.saved_of(id))
	_placement.pan_off_preview = true
	_show_placement_grid(true)
	add_child(_placement)
	_placement.setup(type, base, _data, _walk, _camera, _canvas, Building.blocked(obstacles, farm), _farming.protected_path(),
		_walk_blocked(obstacles, farm), Building.at_of(b), _cleared(farm), int(b.rotation))
	_placement.confirmed.connect(_on_move_confirmed)
	_placement.cancelled.connect(cancel_placement)
	_placement.camera_gesture.connect(camera_gesture)
	_placing_name.text = Building.kind(type).name
	_placing_chip.visible = true
	_refresh_build()
	_focus = Building.center(_walk, _placement.at, base, _placement.rotation_steps)
	_overview = false
	_place_camera()
	return true

## The building being moved (and its yard's animals and drops) hidden while its see-through preview stands in for it
## (README §5: the building becomes the preview; its old place keeps the dashed outline), or shown again.
func _show_moved(shown: bool) -> void:
	if _moving == 0: return
	var node = _buildings.get(_moving, {}).get("node")
	if node is Node3D and is_instance_valid(node): (node as Node3D).visible = shown
	if _farming != null and _farming.livestock != null: _farming.livestock.show_yard(_moving, shown)

## Move in the preview (SEN-C-783 README §2 ⑥): put down on this phone only; the building with its animals and drops
## lands with the Build pop where the preview was; back in the edit mode, its marker dotted amber.
func _on_move_confirmed(at: Vector2i, rotation_steps: int) -> void:
	if _arrange == null or _moving == 0: return
	var id := _moving
	var was: Dictionary = _arrange.spot_of(id)
	end_placement()
	if _arrange == null: return
	_arrange.put(id, at, rotation_steps)
	if not was.is_empty() and (Building.at_of(was) != at or int(was.rotation) != posmod(rotation_steps, 4)):
		var now: Dictionary = _arrange.spot_of(id)
		if not now.is_empty(): _pop(now)

## Save (SEN-C-783 README §4): the whole draft in one save_layout; meanwhile Save and Cancel do nothing and the scene takes no
## touch. No answer in SAVE_WAIT_MS, or none from the server: the parcel is read, the draft on it is a success, else a
## failure. Saved: the mode ends
## (the confirm sound, the fifths back flying into the Bag, a player under a building stepping out where the camera sees
## them). Not saved for want of the server: the draft stays, `Couldn't save. Try again.` above the bar. Refused: the save's
## buildings stand as the server has them, the draft goes, `Couldn't save · <why>` above the bar and the building refused
## ringed red. The connection lost meanwhile: an unsaved draft ends the mode (NOT_SAVED when it is back).
func save_layout() -> void:
	if _arrange == null or _arrange.saving or not _arrange.has_changes(): return
	if _farming.busy:
		# A Save given up on (no answer in time) may still be out: not again until it answers.
		_arrange.tray.caption = Arrange.SAVE_FAILED
		return
	var arrange := _arrange
	var command: Dictionary = arrange.command()
	var before: Dictionary = _farming.farm.get("bag", {}).duplicate()
	var from := _gain_point(command)
	arrange.saving = true
	var box := {"done": false, "reply": {}, "late": false, "before": before, "from": from, "arrange": arrange}
	_send_layout(command, box)
	var deadline := Time.get_ticks_msec() + save_wait_ms
	while not box.done and Time.get_ticks_msec() < deadline and is_inside_tree(): await get_tree().process_frame
	if not is_inside_tree(): return
	var reply: Dictionary = box.reply
	if not box.done or (not reply.get("ok", false) and not reply.has("farm")):
		# README §4: no answer, or none from the server: read the parcel; the draft found there is saved, else it is not.
		box.late = not box.done
		var read: Dictionary = await _farming.read_now()
		if not is_inside_tree(): return
		var saved: bool = read.get("ok", false) and _layout_saved(command, ParcelFarm.normalize(read.get("farm")))
		if saved: box.late = false
		reply = {"ok": true} if saved else {"ok": false, "code": "NETWORK"}
	if is_instance_valid(arrange):
		arrange.saving = false
		# Given up on but still out (SEN-C-800 V-2849): no more editing until it answers, so a late success cannot take
		# changes made after it; Cancel still lets the draft go.
		arrange.waiting = box.late and not box.done
	_finish_save(arrange, reply, before, from)

## A Save's answer shown (save_layout): saved, the mode ends; not reached, the draft stays with SAVE_FAILED; refused, the
## save's buildings back with the reason and the refused building ringed. Nothing when the mode it was sent from is gone.
func _finish_save(arrange: Control, reply: Dictionary, before: Dictionary, from: Vector2) -> void:
	if _arrange != arrange or arrange == null: return   # left meanwhile: the draft went with the mode
	if reply.get("ok", false):
		_unsaved_lost = false   # saved after all: nothing to say once the connection is back
		Sfx.play(Sfx.CONFIRM)
		var gains := {}
		for item: String in _farming.farm.get("bag", {}):
			var more := int(_farming.farm.bag[item]) - int(before.get(item, 0))
			if more > 0: gains[item] = more
		if not gains.is_empty(): _farming.announce_gains(gains, from)
		arrange.clear_draft()
		end_arrange()
		_step_out_if_covered()
		return
	if _unsaved_lost:   # the connection went meanwhile: the mode ends, NOT_SAVED once it is back
		end_arrange()
		return
	if not reply.has("farm"):
		arrange.tray.caption = Arrange.SAVE_FAILED
		return
	# Refused by the server (its farm came back with the reply and is the save now).
	arrange.clear_draft()
	arrange.tray.caption = Arrange.SAVE_REFUSED % _refusal_words(str(reply.get("code", "")))
	var refused = reply.get("detail", {}).get("building") if reply.get("detail") is Dictionary else null
	if refused is int or refused is float: arrange.ring(int(refused))

## The Save's send; one answering after it was given up on (`late`) is shown then (the edit mode held still meanwhile,
## `waiting`), unless the mode is gone.
func _send_layout(command: Dictionary, box: Dictionary) -> void:
	box.reply = await _farming.send_silent(command)
	box.done = true
	var arrange = box.arrange
	if not box.late or not is_instance_valid(arrange) or arrange.saving: return
	arrange.waiting = false
	if box.reply.has("farm") or box.reply.get("ok", false): _finish_save(arrange, box.reply, box.before, box.from)

## Whether `farm` (the parcel read back) has `command`'s layout: each moved building where it was put, the demolished gone.
static func _layout_saved(command: Dictionary, farm: Dictionary) -> bool:
	if farm.is_empty(): return false
	var standing := {}
	for b: Dictionary in ParcelFarm.buildings_of(farm): standing[int(b.id)] = b
	for id in command.demolish: if standing.has(int(id)): return false
	for m: Dictionary in command.moves:
		var b: Dictionary = standing.get(int(m.building), {})
		if b.is_empty() or int(b.x) != int(m.x) or int(b.y) != int(m.y) or int(b.rotation) != int(m.rotation): return false
	return true

## A refused Save's reason in the words of a spot refused in the preview (README §3), the save changed under the draft as
## FARM_CHANGED.
static func _refusal_words(code: String) -> String:
	match code:
		"BUILDING_OVERLAP", "CELL_OCCUPIED": return Building.TAKEN
		"NOT_CORE", "OUT_OF_BOUNDS": return Building.OUTSIDE
		"OUTSIDE_LAND": return Building.OUTSIDE_LAND   # SEN-C-793
		"ON_PATH": return Building.PATH
		"OBSTACLE": return Building.CLEAR
	return Arrange.FARM_CHANGED

## Where a Save's gains fly from: the first demolished building's middle on the screen, else the screen's.
func _gain_point(command: Dictionary) -> Vector2:
	for id in command.demolish:
		var b: Dictionary = _arrange.spot_of(int(id))
		if not b.is_empty(): return screen_point(Building.center(_walk, Building.at_of(b), Building.base_of(b), int(b.rotation)), 1.0)
	return get_viewport().get_visible_rect().size * 0.5

## SEN-C-800 (README §4): the room's connection lost in the edit mode ends it, its changes not saved (a Save already out
## finishes first: its reply or the parcel read says whether it was); once the connection is back, NOT_SAVED says so.
func _on_room_connection(connected: bool) -> void:
	if connected:
		if _unsaved_lost and _arrange == null and _farming != null and _farming._toast != null:
			_farming._toast.show_toast(NOT_SAVED, ToastLayer.Severity.INFO)
		_unsaved_lost = false
		return
	if _arrange == null: return
	_unsaved_lost = _arrange.has_changes()
	if not _arrange.saving: end_arrange()

## C-247 after a Save: a player now under a building steps out where the camera sees them.
func _step_out_if_covered() -> void:
	if _actor == null or _walk.clear_position(_walk.position): return
	_walk.position = _step_out(_walk.position)
	_actor.position = _walk.position
	_focus = _actor.position
	_place_camera()

## Build succeeded (C-114): the building the reply just built grows in with the main farm's overshoot and puffs
## dust round its footprint. One that comes with the save (reopening, a refused Build) only stands there.
## The main farm's puffs are sized for a fence post; round the 2.4 m cottage each one is HOUSE_DUST_SCALE times
## larger, so they read as the clouds of the owner's reference (C-103 screenshot 704).
func _pop(building: Dictionary) -> void:
	var node = _buildings.get(int(building.id), {}).get("node")
	if not node is Node3D: return
	var before := get_child_count()
	Fence.pop_in(self, [node])
	for point in Building.rim(_walk, Building.at_of(building), Building.base_of(building), int(building.rotation)):
		Fence.dust(self, point)
	for i in range(before, get_child_count()):
		var puff := get_child(i) as CPUParticles3D
		if puff == null: continue
		puff.scale_amount_min *= HOUSE_DUST_SCALE
		puff.scale_amount_max *= HOUSE_DUST_SCALE

## The scene follows the save's buildings: new ones stand (no pop; Build pops its own), gone ones leave with their
## walls. A building is matched by id and its spot, so one the save moved or turned is built again.
func _sync_buildings(farm: Dictionary) -> void:
	var wanted := {}
	for b: Dictionary in ParcelFarm.buildings_of(farm): wanted[int(b.id)] = b
	for id: int in _buildings.keys():
		if wanted.has(id) and _spot(wanted[id]) == _spot(_buildings[id].state): continue
		var built: Dictionary = _buildings[id]
		for proxy in built.proxies: _walk.remove_prop(proxy)
		for node in built.wires:
			if is_instance_valid(node): node.queue_free()
		if _fade_out.has(id) and is_instance_valid(built.node):
			_leave(built, float(_fade_out[id]), not wanted.has(id))
		elif is_instance_valid(built.node): built.node.queue_free()
		_fade_out.erase(id)
		_buildings.erase(id)
	for id: int in wanted:
		if not _buildings.has(id): _build_building(wanted[id])

## C-229 a building leaving (README §5): moved, its old model fades over `ms`; stored (`gone`), it shrinks to nothing
## over `ms` with dust round its footprint. Then it is freed.
func _leave(built: Dictionary, ms: float, gone: bool) -> void:
	var node: Node3D = built.node
	node.name = "%sLeaving" % node.name
	if gone:
		var b: Dictionary = built.state
		for point in Building.rim(_walk, Building.at_of(b), Building.base_of(b), int(b.rotation)): Fence.dust(self, point)
	if UiMotion.reduced or not is_inside_tree():
		node.queue_free()
		return
	var tw := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	if gone:
		tw.tween_property(node, "scale", Vector3.ONE * 0.01, UiMotion.secs(ms))
	else:
		for mesh: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false):
			mesh.transparency = 0.0
			tw.parallel().tween_property(mesh, "transparency", 1.0, UiMotion.secs(ms))
	tw.tween_callback(node.queue_free)

## SEN-C-427: a building's on-demand pack could not be downloaded; its miniature stays and the player where they are.
func _download_failed(text: String) -> void:
	if _farming != null and _farming._toast != null: _farming._toast.show_toast(text, ToastLayer.Severity.REFUSED)

static func _spot(b: Dictionary) -> String:
	return "%s %d %d %d %d %d" % [b.type, int(b.x), int(b.y), int(b.width), int(b.depth), int(b.rotation)]

## A saved building, its model (if this client has art for its type) and wall profiles (C-19's model-fitted walking;
## a livestock building's fence runs and parts, its entry open, C-154); a player standing on the new walls steps out.
## A type without art here still keeps its cells from farming (ParcelFarm.building_cells) but has nothing to show or
## bump into.
func _build_building(building: Dictionary) -> void:
	var type := str(building.type)
	var at := Building.at_of(building)
	var base := Building.base_of(building)
	var turns := int(building.rotation)
	var node := Node3D.new()
	node.name = "Building%d" % int(building.id)
	node.transform = Building.transform(_walk, at, base, turns)
	var model := Building.model(type, base, _walk.cell_m)
	if model != null:
		node.add_child(model)
		# SEN-C-427: art in an on-demand pack not downloaded yet stands as its miniature; a failed download says so.
		for waiting in model.find_children("PackBuilding", "", true, false): waiting.download_failed.connect(_download_failed)
	add_child(node)
	var proxies := Building.proxies(_walk, type, at, base, turns, Building.cutouts_of(building))
	var wires := []
	for proxy in proxies:
		_walk.add_prop(proxy)
		if not get_tree().debug_collisions_hint: continue
		var wire := MeshInstance3D.new()
		wire.mesh = proxy.debug_wire()
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.no_depth_test = true
		material.albedo_color = Color("00e5ff")
		wire.material_override = material
		wire.transform = proxy.pose
		add_child(wire)
		wires.append(wire)
	_buildings[int(building.id)] = {"state": building.duplicate(), "node": node, "proxies": proxies, "wires": wires}
	# SEN-C-800: in the edit mode a building may stand over the player until Save (README §5); then they step out.
	if _actor != null and _arrange == null and not _walk.clear_position(_walk.position):
		_walk.position = _step_out(_walk.position)
		_actor.position = _walk.position
		_focus = _actor.position
		_place_camera()

## The nearest clear point to `from`, searched in rings of STEP_OUT_RING_M. C-247: first the nearest one the camera
## sees the player at (no building's model between, `seen`), so a building put down over the player does not leave them
## behind its roof (V-779); only when none is within STEP_OUT_SEEN_RINGS, the nearest clear one as before.
func _step_out(from: Vector3) -> Vector3:
	var boxes := _building_boxes()
	var nearest = null
	for ring in range(1, STEP_OUT_SEEN_RINGS):
		for k in 32:
			var p := from + Vector3.FORWARD.rotated(Vector3.UP, TAU * k / 32.0) * ring * STEP_OUT_RING_M
			if not _walk.clear_position(p): continue
			if seen(p, boxes): return p
			if nearest == null and ring < STEP_OUT_RINGS: nearest = p
	return nearest if nearest != null else _walk.point(_data.spawn)

## C-247: whether the camera sees a player standing at `at`: from each of STEP_OUT_SEEN_Y over it, the line to the
## camera (orthographic: along its back axis) passes through none of `boxes` (_building_boxes, by default now).
func seen(at: Vector3, boxes = null) -> bool:
	if _camera == null: return true
	var back := _camera.global_basis.z.normalized()
	for box: AABB in (boxes if boxes is Array else _building_boxes()):
		for y: float in STEP_OUT_SEEN_Y:
			if box.intersects_ray(at + Vector3(0, y, 0), back) != null: return false
	return true

## The world bounds of every shown standing building's model parts, at its full size (SEN-C-800: one still popping in
## after the edit mode's Move counts as it will stand).
func _building_boxes() -> Array:
	var out := []
	for built: Dictionary in _buildings.values():
		var node = built.get("node")
		if not node is Node3D or not is_instance_valid(node) or not (node as Node3D).is_visible_in_tree(): continue
		var n := node as Node3D
		var full := Transform3D(n.global_basis.orthonormalized(), n.global_position)
		for mesh: VisualInstance3D in n.find_children("*", "VisualInstance3D", true, false):
			if not mesh.is_visible_in_tree(): continue
			var local := Transform3D.IDENTITY
			var part: Node = mesh
			while part != n and part is Node3D:
				local = (part as Node3D).transform * local
				part = part.get_parent()
			out.append(full * local * mesh.get_aabb())
	return out

# For the parcel's opaque silhouettes use two coverage samples instead of four;
# never raise a player's lower setting. This is viewport-local, not a project
# default. Multiple previews in one viewport release the original setting last.
const PARCEL_AA_LEASE := &"sensen_dynamic_farm_aa_lease"
var _aa_view: Viewport

func _take_parcel_aa() -> void:
	if is_instance_valid(_aa_view): return
	var view := get_viewport()
	if view.has_meta(PARCEL_AA_LEASE):
		view.get_meta(PARCEL_AA_LEASE).users += 1
	elif view.msaa_3d > Viewport.MSAA_2X:
		view.set_meta(PARCEL_AA_LEASE, {"original": view.msaa_3d, "users": 1})
		view.msaa_3d = Viewport.MSAA_2X
	else:
		return
	_aa_view = view

func _exit_tree() -> void:
	_release_parcel_aa()
	Music.stop(Music.FADE_OUT_MS, self)   # SEN-C-814: leaving the farm, its music fades out (only the one this farm began)
	if visits != null: visits.stop()   # C-392: out of the farm's room, its cards closed

## SEN-C-812: the ambience in over SfxLoop's 80 ms. It processes on its own (PROCESS_MODE_ALWAYS) so that it can fade
## out once suspend() has stopped the farm's processing; it goes with the farm.
func _start_ambience() -> void:
	if ambience != null: return
	ambience = SfxLoop.make(self, AMBIENCE)
	ambience.process_mode = Node.PROCESS_MODE_ALWAYS
	ambience.set_level(1.0)

func _release_parcel_aa() -> void:
	if not is_instance_valid(_aa_view) or not _aa_view.has_meta(PARCEL_AA_LEASE): return
	var lease: Dictionary = _aa_view.get_meta(PARCEL_AA_LEASE)
	lease.users -= 1
	if lease.users == 0:
		if _aa_view.msaa_3d == Viewport.MSAA_2X:
			_aa_view.msaa_3d = lease.original
		_aa_view.remove_meta(PARCEL_AA_LEASE)
	_aa_view = null

func _setup_world() -> void:
	_take_parcel_aa()
	var env := Environment.new()
	_clouds = ShaderMaterial.new()
	_clouds.shader = SKY_SHADER
	env.sky = Sky.new()
	env.sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.sky.sky_material = _clouds
	env.background_mode = Environment.BG_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c4e5ed")
	env.ambient_light_energy = 0.57
	_environment = WorldEnvironment.new()
	_environment.environment = env
	add_child(_environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Shade.SUN_DEGREES
	sun.light_color = Color("fff4e0")
	sun.light_energy = 0.90
	sun.shadow_enabled = RenderingServer.get_current_rendering_method() != "gl_compatibility"
	sun.shadow_opacity = 1.0
	sun.shadow_bias = 0.1
	sun.shadow_normal_bias = 0.52
	sun.shadow_blur = 0.80
	sun.directional_shadow_max_distance = 30.0
	sun.directional_shadow_fade_start = 1.0
	sun.directional_shadow_pancake_size = 4.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(_camera)
	_camera.make_current()
	_normal_size = CameraRules.close_view_size(get_viewport().get_visible_rect().size) * CameraRules.P0_VIEW_K

## C-289 (W-1001: a phone's first entry still stalled after the layout): where the opening's time goes, for the host's
## PARCEL_LOAD line: [stage, µs (Time.get_ticks_usec), pipelines compiled so far], from _ready on.
var load_marks: Array = []

func _mark(stage: String) -> void:
	var pipelines := 0
	for monitor in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH,
			Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW,
			Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		pipelines += int(Performance.get_monitor(monitor))
	load_marks.append([stage, Time.get_ticks_usec(), pipelines])

## C-289: still loading, for the host's loading layer: not ready yet, or one's own parcel still reading its save.
func loading() -> bool:
	if _failed: return false
	return not _ready_sent or (_farming != null and not _farming.loaded() and not _farming.unavailable)

func _on_avatar_ready(_config) -> void:
	# The merged body, or its parts shown separately while an unusable read back is retried (C-248).
	if not MergedAssembler.shows_body(_rig.skeleton):
		_fail("The player appearance is incomplete.")
		return
	_avatar_loaded = true
	_mark("avatar")
	_play("idle")
	_make_pail()

func _process(delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_task_done.emit()
		return
	if _stage_waiting:
		_stage_waiting = false
		_stage_drawn.emit()
		return
	if _failed or _suspended or _walk == null: return
	if _clouds != null:
		_cloud_drift += CLOUD_DRIFT * delta
		_clouds.set_shader_parameter("drift", _cloud_drift)
	if not _ready_sent:
		if _avatar_loaded and _shade.complete:
			_ready_sent = true
			_mark("up")
			_summary.shadows = _shade.metrics.duplicate(true)
			_summary.ready_ms = Time.get_ticks_msec() - _started_ms
			preview_ready.emit(_summary.duplicate(true))
			# Only once the scene is up: building it in one frame stalls the main thread for seconds, and an
			# HTTP request started during that stall times out (V-123). Built for the host, frame by frame, its save
			# was already asked for after the farm's set-up (prefetch_enter).
			if _farming != null: _farming.enter()
			# C-392 / C-391: the farm's room, joined once the scene is up (as the save is read: no request in a stall).
			if visits != null: visits.start(_actor.position, _visit_state)
			# SEN-C-814: the farm's music, on the player's own farm and a visited one (not a map preview), until the
			# farm leaves (_exit_tree); the cottage or the dressing room pushed over it do not stop it.
			if _args.get("own_parcel") == true or visiting():
				Music.play(Music.FARM, self)
				_start_ambience()
		elif loading_timed_out(delta):
			_fail("The farm preview could not finish loading.")
		return
	if not _focused: return
	var dt := clampf(delta,0,0.1)
	# C-392: the visitors walk and their names follow them, placing a building too (the camera may pan meanwhile).
	if visits != null:
		visits.step(dt, _actor.position, _camera, profile_open())
		visits.place_pill(_place_chip)   # C-391: the visitor's people pill left of the place chip (none on one's own farm)
		visits.step_emotes(dt, self_box(), can_emote(), profile_open())   # C-398
		visits.step_chat(Emotes.head_of(self_box()) if self_box().has_area() else Vector2.INF, chat_hidden())   # C-828
	if phone_key != null: phone_key.visible = not (visits != null and visits.is_open())   # SEN-C-598: under its cards
	_wave_left = maxf(0.0, _wave_left - dt)
	if _placement != null:
		# C-247: a placement or Move preview holds the player and the camera, but the farm's clock goes on as in the
		# arrange mode: the Energy chip's `+1 in m:ss` counts, animals walk and lay (V-779). Held: no key, no pickup.
		if _farming != null:
			_farming.update(dt, _walk.cell_at(_actor.position + _facing * _walk.cell_m * 0.8), false, _actor.position, _facing)
		return
	var input := _movement
	input = input.limit_length(1.0)
	# Until the save is applied the parcel is covered; the player waits at the arrival point.
	if _farming != null and not _farming.loaded(): input = Vector2.ZERO
	var steering := not input.is_zero_approx()
	var moving := false
	if _labour_left > 0.0:
		# The labour clip holds the player still, stick or not (the main farm's labour beat), but for the dig's step in.
		if _dig_step_left > 0.0: _step_in(dt)
		_labour_left -= dt
		if _labour_left <= 0.0:
			_play("idle")   # the carry pose while the pail is kept in hand (C-606)
			if not _carrying: _put_pail_away()
			_put_tools_away()
	else:
		if steering and not _route.is_empty(): _end_route("cancelled")
		if not _route.is_empty():
			moving = _follow_route(dt)
		else:
			var right := _camera.global_basis.x
			right.y = 0
			var forward := -_camera.global_basis.z
			forward.y = 0
			var direction := right.normalized()*input.x-forward.normalized()*input.y
			var previous: Vector3 = _walk.position
			_walk.move(direction*SPEED*dt)
			_actor.position = _walk.position
			moving = _actor.position.distance_to(previous) > 0.0001
			# Turn toward the stick even when blocked, so the key can target what the player pushes against.
			if not direction.is_zero_approx(): _facing = direction.normalized()
			if moving:
				_wave_left = 0.0
				_actor.look_at(_actor.position+direction,Vector3.UP)
				_play("run")
			elif _wave_left <= 0.0:   # C-398: Wave plays out where the player stands
				_play("idle")
	if _farming != null:
		_farming.update(dt, _walk.cell_at(_actor.position + _facing * _walk.cell_m * 0.8), steering,
			_actor.position, _facing)
	_ease_turn(dt)
	if _door != null:
		var facilities := _facilities_shown()
		_door.refresh(_actor.position, facilities)
		if _stall_key != null: _stall_key.refresh(_actor.position, facilities)
	if _workshops != null and _farming != null:
		_workshops.refresh(_actor.position, _facilities_shown(), _farming.server_now())
	if steering: _showing_house = false
	if _shake_left > 0.0: _shake_left = maxf(0.0, _shake_left - dt)
	if not _overview and not _showing_house and _arrange == null:
		var size := get_viewport().get_visible_rect().size
		var safe := Rect2(size*Vector2(0.23,0.26),size*Vector2(0.54,0.48))
		_focus += CameraRules.follow_shift(_camera,_actor.position,safe)
		if input.is_zero_approx() and _route.is_empty(): _focus = _focus.lerp(_actor.position,minf(dt*2.8,1.0))
		_place_camera()

## Adds one drawn frame (at most LOAD_FRAME_CAP_S of it) to the loading time; true once it passes LOAD_LIMIT_S.
func loading_timed_out(delta: float) -> bool:
	_loading_s += clampf(delta, 0.0, LOAD_FRAME_CAP_S)
	return _loading_s > LOAD_LIMIT_S

## The Energy card's Rest tile (`Show home`, C-148): the camera turns to the cottage and stays there until the
## player moves; it never walks the player there or rests for them (LOCK-09: tiles only guide).
## Whether the farm's facility buttons show now (C-224's cottage door, SEN-C-778's home stall, SEN-C-777's workshops): the
## farm open, no mode or overlay holding the screen.
func _facilities_shown() -> bool:
	return _farming.loaded() and not _farming.held and _placement == null and _arrange == null and not book_open() and not profile_open() \
		and not _farming.bag_open() and not _farming.phone_open() and _farming.energy_modal == "" and not stall_open() and not _farming.workshop_open()

## SEN-C-778: a cell's middle on the ground, in scene space (the home stall finds the door's cell nearest it).
func cell_point(cell: Vector2i) -> Vector3:
	return _walk.point(cell)

## SEN-C-778 (R47): the home stall: the player walks up to it (the cottage's front cell nearest it) and its panel opens
## over the farm, the save the farm holds drawn at once; closing it reads the save again (coins, the bag).
func open_home_stall() -> void:
	if _stall_opening or stall_open() or _in_cottage or _cottage_opening or _farming == null or not _farming.loaded() \
			or _farming.busy or _back_sent:
		return
	var cell = _stall_key.stand_cell() if _stall_key != null else null
	if cell == null: return
	_stall_opening = true
	var reached := await approach([cell])
	_stall_opening = false
	if reached != "ok" or _suspended or _back_sent or stall_open(): return
	_movement = Vector2.ZERO
	_controls.reset()
	_stall = Town.open(_canvas, Town.HOME_STALL, _farming.store, _data.block_id, Town.MET_PATH, _farming.farm, _farming.farm_version)
	_stall.closed.connect(_stall_closed.bind(_stall))

func _stall_closed(stall: Control) -> void:
	if _stall == stall: _stall = null
	if _farming != null and is_inside_tree(): _farming.reload()

## SEN-C-778: whether the home stall's panel is open over the farm.
func stall_open() -> bool: return is_instance_valid(_stall) and not _stall.is_queued_for_deletion()

## C-224: the save the farming node holds (the cottage door reads its cottage).
func farm_state() -> Dictionary:
	return _farming.farm if _farming != null else {}

## A built building's node by id (C-224: the cottage door), or null.
func building_node(id: int) -> Node3D:
	var node = _buildings.get(id, {}).get("node")
	return node if node is Node3D else null

## C-224 (SEN-C-220 ③): the cottage's door: the player walks up to it and goes in — the interior is pushed over the farm
## with the parcel's save; coming back, the farm reads the save again (resume).
func open_cottage() -> void:
	if _cottage_opening or _in_cottage or _farming == null or not _farming.loaded() or _farming.busy: return
	var cell = Space.door_cell(_farming.farm)
	if cell == null: return
	_cottage_opening = true
	var reached := await approach([cell])
	_cottage_opening = false
	if reached != "ok" or _suspended: return
	var router := get_node_or_null("/root/AppRouter")
	if router == null: return
	# C-353: the bag's blueprint pictures drawn as the farm's book draws them (cell_m); C-358: its materials named by the
	# farm's own table (item_names).
	var room: Node = router.push_instance(COTTAGE, {"store": _farming.store, "parcel_id": _data.block_id, "farm": _farming.farm,
		"farm_version": _farming.farm_version, "clock_offset": _farming.server_now() - int(Time.get_unix_time_from_system() * 1000.0),
		"cell_m": _walk.cell_m, "item_names": _farming.item_names()})
	_in_cottage = room != null

## SEN-C-777: a processing building's button, strip or body: the player walks up beside its footprint and its panel opens
## (ParcelFarming.open_workshop).
func open_workshop(id: int) -> void:
	if _workshop_opening or _farming == null or not _farming.loaded() or _farming.busy or _farming.workshop_open(): return
	var b := {}
	for x: Dictionary in ParcelFarm.buildings_of(_farming.farm): if int(x.id) == id: b = x
	if b.is_empty(): return
	_workshop_opening = true
	var reached := await approach(ParcelFarm.building_footprint(b))
	_workshop_opening = false
	if reached != "ok" or _suspended: return
	_farming.open_workshop(id)

## SEN-C-629: the Energy card's Coffee tile, `Show on map` (LOCK-08): the farm leaves for the map, which opens on
## Washington Square's pin (Jasmine's Travel Post). The player is not moved and nothing is entered.
func show_on_map() -> void:
	if _back_sent: return
	TownEntry.request_focus()
	_request_back()

func show_house() -> void:
	var home := ParcelFarm.home_building(_farming.farm) if _farming != null else {}
	var node = _buildings.get(int(home.get("id", -1)), {}).get("node")
	if not node is Node3D: return
	_focus = node.position
	_overview = false
	_showing_house = true
	_place_camera()

## Walks the player beside `cells` (8 neighbours, sides preferred) and turns them to face the
## cells, along a route around everything the walker collides with (C-73). Returns "ok" there,
## "unreachable" when no route exists or the walk stalls, "cancelled" when the stick or a pause
## ends it first. Already within reach, it only turns. `stands` ({cell: extra cost}, C-202: the barn
## trough's filling spot) replaces the cells beside them as where to stand. C-619: `only_stands`, the player counts as
## there only on one of `stands` (an outer object's reach is its own, not the cells' beside it).
func approach(cells: Array, stands := {}, only_stands := false) -> String:
	if _walk == null or cells.is_empty(): return "unreachable"
	if not _route.is_empty(): _end_route("cancelled")
	_paths.forget()
	var goals: Dictionary = stands if not stands.is_empty() else _paths.stand_cells(cells)
	if goals.has(_walk.cell_at(_walk.position)) or (not only_stands and _within_reach(cells)):
		_face_cells(cells)
		return "ok"
	var route: Array[Vector3] = _paths.route(_walk.position, goals)
	if route.is_empty(): return "unreachable"
	_route = route
	_route_stuck_s = 0.0
	var result: String = await approach_finished
	if result == "ok": _face_cells(cells)
	return result

## C-619: a second tap elsewhere stops the walk under way (its approach returns "cancelled", as the stick's does).
func stop_walk() -> void:
	if not _route.is_empty(): _end_route("cancelled")

## Plays the main farm's labour clip for `verb` (AnimPlaceholders.clip_for) facing `cells`,
## holding the player still for `seconds`. Presentation only: commands are the caller's.
## Fill and Water use the pail actions; Till and Flatten use the spade unless this is a bare-handed gather fallback.
func labour(verb: String, cells: Array, seconds: float, with_spade := true) -> void:
	_face_cells(cells)
	_labour_left = seconds
	_dig_step_left = 0.0   # C-683: only the spade's dig steps in (below)
	if PAIL_MOTIONS.has(verb) and _take_pail():
		_clip = ""   # the same action twice in a row (watering cell after cell) starts again
		_put_tools_away()   # C-608: no spade (nor axe) beside the pail
		_play("%s/%s" % [PAIL_LIBRARY, PAIL_MOTIONS[verb]])
		return
	_put_pail_away()
	_put_tools_away()
	if verb == "till" and with_spade and _take_grip() != null:
		_dig_step = dig_step(cells)
		_dig_step_left = DIG_STEP_S if _dig_step != Vector3.ZERO else 0.0
		var player := _rig.get_node("AnimationPlayer") as AnimationPlayer
		if not player.has_animation_library(SPADE_LIBRARY): player.add_animation_library(SPADE_LIBRARY, SPADE_ACTIONS)
		_play(SPADE_CLIP)
		# If the pail is shrinking, its final callback hands over the grip instead.
		if _pail == null or not _pail.visible: _show_tool("Spade")
		return
	_play(AnimPlaceholders.clip_for(verb))
	if AnimPlaceholders.is_placeholder(verb) and _rig != null: AnimPlaceholders.play_fallback(_rig, seconds)

## C-683: the step in before the spade comes down on the one cell of `cells`: toward its centre until the player stands
## a cell away from it (zero when they already do, or nearer), never off the cell they stand on (the next may hold a crop
## or a prop): as far as its edge allows, less DIG_STEP_EDGE.
func dig_step(cells: Array) -> Vector3:
	if _walk == null or cells.size() != 1: return Vector3.ZERO
	var to: Vector3 = _walk.point(cells[0]) - _walk.position
	to.y = 0.0
	var gap: float = to.length() - _walk.cell_m
	if gap < DIG_STEP_MIN: return Vector3.ZERO
	var step := to.normalized() * gap
	var mid: Vector3 = _walk.point(_walk.cell_at(_walk.position))
	var half: float = _walk.cell_m * 0.5 - DIG_STEP_EDGE
	var share := 1.0
	for axis: int in [0, 2]:
		if absf(step[axis]) < 0.00001: continue
		share = minf(share, maxf(0.0, (mid[axis] + signf(step[axis]) * half - _walk.position[axis]) / step[axis]))
	return step * share if (step * share).length() >= DIG_STEP_MIN else Vector3.ZERO

## One frame of the dig's step in, at an even pace over what is left of DIG_STEP_S.
func _step_in(dt: float) -> void:
	var share := minf(dt / _dig_step_left, 1.0)
	var part := _dig_step * share
	_dig_step -= part
	_dig_step_left = maxf(0.0, _dig_step_left - dt)
	_walk.move(part)
	_actor.position = _walk.position

## How long `verb`'s labour plays: a pail action its own length (Fill 2.22 s, Water 2.28 s), else `default`.
func labour_seconds(verb: String, default: float) -> float:
	var motion = PAIL_MOTIONS.get(verb)
	return PAIL_ACTIONS.get_animation(motion).length if motion != null and PAIL_ACTIONS.has_animation(motion) else default

## The pail in the right hand with its actions on the rig's player, kept there (C-606) until put away; false without a
## rig (nothing to hold it).
func _take_pail() -> bool:
	if not _make_pail(): return false
	_carrying = true
	_show_pail(true)
	return true

## The pail on the rig, hidden, and its actions on the rig's player; false without a rig.
func _make_pail() -> bool:
	var player := _rig.get_node_or_null("AnimationPlayer") as AnimationPlayer if _rig != null else null
	if player == null or _rig.get_node_or_null("Skeleton3D") == null: return false
	if not player.has_animation_library(PAIL_LIBRARY): player.add_animation_library(PAIL_LIBRARY, PAIL_ACTIONS)
	if _pail == null:
		_pail = PAIL_GESTURE.instantiate() as Node3D
		_pail.name = "BucketGesture"   # the actions' tracks name it
		_pail.visible = false
		_rig.add_child(_pail)
		var carry := PAIL_ACTIONS.get_animation(PAIL_CARRY.get_file())
		for t in carry.get_track_count():
			var bone := String(carry.track_get_path(t).get_concatenated_subnames())
			if carry.track_get_type(t) == Animation.TYPE_ROTATION_3D and (bone in CARRY_ARM
					or (bone.ends_with("_R") and CARRY_FINGERS.any(func(f): return bone.begins_with(f)))):
				_carry_arm[bone] = carry.rotation_track_interpolate(t, 0.0)
		_carry_arm["Shoulder_R"] = (_carry_arm["Shoulder_R"] as Quaternion) * Quaternion(Vector3.UP, CARRY_RUN_OUT)
	return true

## The pail out of the hand: it shrinks away (C-606), or goes at once (`at_once`: the scene suspended).
func _put_pail_away(at_once := false) -> void:
	if _rig != null: _rig.hold_bones({}, 0.0 if at_once else MOTION_BLEND_S)
	_carrying = false
	_show_pail(false, at_once)

## C-606: the pail grows into the hand (`shown`) or shrinks out of it over PAIL_SHOW_S; `at_once` shows or hides it now.
func _show_pail(shown: bool, at_once := false) -> void:
	if _pail == null: return
	var grip := _pail.get_node("Hand/Grip") as Node3D
	if _pail_tween != null:
		_pail_tween.kill()
		_pail_tween = null
	if at_once or (not shown and not _pail.visible):
		_pail.visible = shown
		grip.scale = Vector3.ONE
		return
	if not _pail.visible:
		grip.scale = Vector3.ONE * 0.01   # not 0: a zero scale has no basis to place the pail with
		_pail.visible = true
	_pail_tween = create_tween()
	_pail_tween.tween_property(grip, "scale", Vector3.ONE if shown else Vector3.ONE * 0.01, PAIL_SHOW_S) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if shown else Tween.EASE_IN)
	if not shown:
		_pail_tween.tween_callback(func():
			_pail.visible = false
			grip.scale = Vector3.ONE
			if _clip == SPADE_CLIP and _labour_left > 0.0: _show_tool("Spade"))

## C-606: a Fill's or a Water's reply is in: the pail stays in hand while it holds water (`kept`), else it is put away,
## now or, while its action still plays, as the action ends.
func keep_pail(kept: bool) -> void:
	if kept or not _carrying: return
	if _labour_left > 0.0:
		_carrying = false   # put away as the action ends (_process)
		return
	_put_pail_away()
	if _clip == PAIL_CARRY: _play("idle")

## C-236: one gathering hit of `kind` (tree, rock, flower, bush, weed) facing `cells`: its clip from the start (each
## press re-arms it), the axe or the pick in hand (none for a pull), the player held still for the clip. Returns the
## clip's length; without the clip (no rig) the main farm's labour clip of its fallback for the cycle's length.
func gesture(kind: String, cells: Array, toward = null) -> float:
	if toward is Vector3 and not (toward as Vector3).is_zero_approx():
		_facing = (toward as Vector3).normalized()
		_actor.look_at(_actor.position + _facing, Vector3.UP)
	else: _face_cells(cells)
	var clip := GatherFx.clip(kind)
	var player := _rig.get_node_or_null("AnimationPlayer") as AnimationPlayer if _rig != null else null
	if clip.is_empty() or player == null or _rig.get_node_or_null("Skeleton3D") == null:
		var seconds := GatherFx.cycle_s(kind)
		labour(str(GatherFx.kind(kind).get("clip_fallback", "labour_harvest")).trim_prefix("labour_"), cells, seconds, false)
		return seconds
	if not player.has_animation_library(GatherFx.LIBRARY): player.add_animation_library(GatherFx.LIBRARY, GATHER_ACTIONS)
	_put_pail_away()
	_show_tool(str(GatherFx.GRIP.get(GatherFx.tool_of(kind), "")))
	_clip = ""   # the same clip again starts again
	player.stop()
	_play(clip, 0.0)   # the hit from its first frame, as C-236 timed it (no crossfade, C-606)
	var length := player.get_animation(clip).length
	_labour_left = length
	_dig_step_left = 0.0
	return length

## C-246 (V-786, SEN-C-234 README §5): before a pull the gatherer steps up to the herb or weed at `at`, so the hand
## closes on its stem instead of crouching up to a metre off; at walking speed, on open ground only (the walk's
## collision). Returns the direction to face it with ("cancelled" as a zero vector when the stick took over).
## V-858 ①: the spot is one where the hand meets the stem (`pull_stand`), from whichever side has room: a herb against a
## rock is pulled from beside or behind it, not from the rock's edge with the hand on the stone.
func step_to_plant(at: Vector3) -> Vector3:
	var from: Vector3 = _walk.position
	var stand := pull_stand(at)
	if stand.is_empty():
		# Nowhere around the stem has room for the body: as before, as far up the straight line as is open, facing it.
		var to: Vector3 = at - from
		to.y = 0.0
		var toward: Vector3 = to.normalized() if to.length() > 0.01 else _facing
		var goal: Vector3 = at - toward * PULL_GRIP.length()
		goal.y = from.y
		var last: Vector3 = from
		for i in range(1, PULL_STEP_SAMPLES + 1):
			var p: Vector3 = from.lerp(goal, float(i) / PULL_STEP_SAMPLES)
			if not _walk.clear_position(p): break
			last = p
		stand = {"at": last, "forward": toward.rotated(Vector3.UP, atan2(PULL_GRIP.y, PULL_GRIP.x)), "route": [last]}
	var route: Array = stand.route
	if (stand.at as Vector3).distance_to(from) > 0.02 and not route.is_empty():
		if not _route.is_empty(): _end_route("cancelled")
		_route.assign(route)
		_route_stuck_s = 0.0
		if await approach_finished == "cancelled": return Vector3.ZERO
	return stand.forward

## Where to stand to pull the herb at `at` (V-858 ①): {at, forward, route} for the open spot nearest the player with the
## stem at the hand (PULL_GRIP ahead and to the right of `forward`), {} when none has room. A spot on a straight line
## from the player comes first; behind an obstacle, the walk's own grid route leads there (the last leg straight).
func pull_stand(at: Vector3) -> Dictionary:
	var from: Vector3 = _walk.position
	var spots := []
	for i in PULL_STANDS:
		var forward := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / PULL_STANDS)
		# The one facing straight from the player's side first: no turn on the spot when there is room right there.
		var to: Vector3 = at - from
		to.y = 0.0
		if i == 0 and to.length() > 0.01: forward = to.normalized().rotated(Vector3.UP, atan2(PULL_GRIP.y, PULL_GRIP.x))
		var spot: Vector3 = at - forward * PULL_GRIP.x - forward.cross(Vector3.UP) * PULL_GRIP.y
		spot.y = from.y
		if _walk.clear_position(spot): spots.append({"at": spot, "forward": forward, "far": spot.distance_to(from)})
	if spots.is_empty(): return {}
	spots.sort_custom(func(a, b): return a.far < b.far)
	for spot: Dictionary in spots:
		if spot.far <= 0.02 or _paths.segment_clear(from, spot.at):
			spot.route = [spot.at]
			return spot
	_paths.forget()
	for n in mini(spots.size(), PULL_ROUTE_TRIES):
		var spot: Dictionary = spots[n]
		var route: Array[Vector3] = _paths.route(from, {_walk.cell_at(spot.at): 0.0})
		if route.is_empty() or not _paths.segment_clear(route.back(), spot.at): continue
		route.append(spot.at)
		var length := 0.0
		var last := from
		for p: Vector3 in route:
			length += last.distance_to(p)
			last = p
		if length > PULL_ROUTE_MAX_M: continue
		spot.route = route
		return spot
	return {}

## How much of the current gathering or labour clip is still to play (s); 0 once the player is free.
func labour_left() -> float:
	return maxf(_labour_left, 0.0)

## The hit was cut short (the stick moved before contact, or after it to skip the follow-through): the player is free.
func cut_labour() -> void:
	if _labour_left <= 0.0: return
	_labour_left = 0.0
	_dig_step_left = 0.0
	_play("idle")
	_put_tools_away()

## C-236: the pulled-up herb or weed `model` in the right hand (C-235: it stays there until the reply), recoloured with
## its batch's `mesh`; `shown` false puts it away. `refused`: it fades out first (the grip's `refuse`, 0.2 s).
func hold_plant(model: String, shown: bool, mesh: Mesh = null, refused := false) -> void:
	var grip := _take_grip()
	if grip == null: return
	var player := grip.get_node_or_null("AnimationPlayer") as AnimationPlayer
	var held := str(GatherFx.HELD.get(model, ""))
	for name: String in GatherFx.HELD.values():
		var node := grip.get_node_or_null("Hand/Grip/" + name) as Node3D
		if node == null: continue
		if shown:
			node.visible = name == held
			if name == held and mesh != null:
				for part: MeshInstance3D in node.find_children("pg_*", "MeshInstance3D", true, false): part.mesh = mesh
		elif not refused: node.visible = false
	if shown and player != null and player.has_animation("reset"): player.play("reset")
	if not shown and refused and player != null and player.has_animation("refuse"):
		player.play("refuse")
		get_tree().create_timer(player.get_animation("refuse").length).timeout.connect(func():
			for name: String in GatherFx.HELD.values():
				var node := grip.get_node_or_null("Hand/Grip/" + name) as Node3D
				if node != null: node.visible = false
			if player.has_animation("reset"): player.play("reset"))

func _take_grip() -> Node3D:
	if _rig == null or _rig.get_node_or_null("Skeleton3D") == null: return null
	if _grip == null:
		_grip = GATHER_GRIP.instantiate() as Node3D
		_grip.name = "GatherGrip"
		_rig.add_child(_grip)
	return _grip

func _put_tools_away() -> void:
	if _grip == null: return
	_grip.get_node("TurnedEarth").visible = false
	for name: String in GRIP_TOOLS:
		var node := _grip.get_node_or_null("Hand/Grip/" + name) as Node3D
		if node != null: node.visible = false

## `tool` (one of GRIP_TOOLS, "" for a bare hand) in the right hand, the grip's other tools put away; nothing without a rig.
func _show_tool(tool: String) -> void:
	var grip := _take_grip()
	if grip == null: return
	grip.get_node("TurnedEarth").visible = tool == "Spade"
	for name: String in GRIP_TOOLS:
		var node := grip.get_node_or_null("Hand/Grip/" + name) as Node3D
		if node != null: node.visible = name == tool

## C-236: the gatherer's clip holds still for `ms` on contact (the approved hit-stop).
func hitstop(ms: int) -> void:
	var player := _rig.get_node_or_null("AnimationPlayer") as AnimationPlayer if _rig != null else null
	if player == null: return
	player.speed_scale = 0.0
	get_tree().create_timer(ms / 1000.0).timeout.connect(func(): if is_instance_valid(player): player.speed_scale = 1.0)

## C-236: the camera shakes `metres` for `ms` (a tree landing; never under reduced motion, the caller's rule).
func shake_camera(metres: float, ms: float) -> void:
	_shake_m = metres
	_shake_s = ms / 1000.0
	_shake_left = _shake_s

## Standing on a cell beside `cells`, not on one of them, near enough to reach.
func _within_reach(cells: Array) -> bool:
	var here: Vector2i = _walk.cell_at(_walk.position)
	if here in cells: return false
	for cell: Vector2i in cells:
		var d: Vector2i = cell - here
		if absi(d.x) <= 1 and absi(d.y) <= 1 and _walk.position.distance_to(_walk.point(cell)) <= REACH_CELLS * _walk.cell_m:
			return true
	return false

func _face_cells(cells: Array) -> void:
	var centre := Vector3.ZERO
	for cell: Vector2i in cells: centre += _walk.point(cell)
	var to: Vector3 = centre / cells.size() - _walk.position
	to.y = 0
	if to.length() < 0.01: return
	_facing = to.normalized()
	_actor.look_at(_actor.position + _facing, Vector3.UP)

## One frame along the route at walking speed; true when the player moved.
func _follow_route(dt: float) -> bool:
	var previous: Vector3 = _walk.position
	var budget := SPEED * dt
	while budget > 0.00001 and not _route.is_empty():
		var to: Vector3 = _route[0] - _walk.position
		to.y = 0
		var length := to.length()
		if length <= budget:
			_walk.move(to)
			budget -= length
			if _walk.position.distance_to(_route[0]) > 0.02: break
			_route.pop_front()
		else:
			_walk.move(to / length * budget)
			budget = 0.0
	_actor.position = _walk.position
	var step: Vector3 = _walk.position - previous
	step.y = 0
	if step.length() > 0.0001:
		_facing = step.normalized()
		_actor.look_at(_actor.position + _facing, Vector3.UP)
		_play("run")
	if _route.is_empty():
		_play("idle")
		_end_route("ok")
	elif step.length() < SPEED * dt * ROUTE_STUCK_RATIO:
		_route_stuck_s += dt
		if _route_stuck_s >= ROUTE_STUCK_S:
			_play("idle")
			_end_route("unreachable")
	else:
		_route_stuck_s = 0.0
	return step.length() > 0.0001

func _end_route(result: String) -> void:
	_route.clear()
	_route_stuck_s = 0.0
	approach_finished.emit(result)

func _place_camera() -> void:
	if _camera == null: return
	_camera.size = _normal_size * _zoom
	var shake := Vector3.ZERO
	if _shake_left > 0.0 and _shake_s > 0.0:
		var k := _shake_left / _shake_s
		shake = Vector3(sin(_shake_left * 90.0), 0.0, cos(_shake_left * 70.0)) * _shake_m * k
	CameraRules.place(_camera,_focus + shake)
	CameraRules.fit_ground_depth(_camera, Cliff.LOWEST_Y, 5.0)

## C-288 (G05): the zoom changed by `factor` (a pinch's ratio; over 1 out), about the screen's middle.
func zoom_by(factor: float) -> void:
	_zoom = clampf(_zoom * factor, ZOOM_IN_MIN, maxf(_zoom, zoom_out_limit()))
	_overview = false
	_place_camera()

## C-288 (G05): two fingers in the placement preview: zoomed by `factor` about `from` (the fingers' middle), then the
## ground under `from` follows the fingers to `to`.
func camera_gesture(from: Vector2, to: Vector2, factor: float) -> void:
	if _camera == null: return
	var plane := Plane(Vector3.UP, 0.0)
	var before = plane.intersects_ray(_camera.project_ray_origin(from), _camera.project_ray_normal(from))
	_zoom = clampf(_zoom * factor, ZOOM_IN_MIN, maxf(_zoom, zoom_out_limit()))
	_overview = false
	_place_camera()
	var after = plane.intersects_ray(_camera.project_ray_origin(to), _camera.project_ray_normal(to))
	if before is Vector3 and after is Vector3:
		_focus += (before as Vector3) - (after as Vector3)
		_focus.y = 0.0
		_place_camera()

func zoom() -> float: return _zoom

## C-288 (G05): how far out a pinch may go from the current view's middle: ZOOM_OUT_NEAR, or the zoom that shows the
## whole yard around it (see ZOOM_OUT_CAP).
func zoom_out_limit() -> float:
	if _camera == null or _data.is_empty(): return ZOOM_OUT_NEAR
	if _yard_span == null: _yard_span = _yard_extent()
	var span: Rect2 = _yard_span
	if span.size == Vector2.ZERO: return ZOOM_OUT_NEAR
	var right := _camera.global_basis.x
	var up := _camera.global_basis.y
	var mid := Vector2(_focus.dot(right), _focus.dot(up))
	var half := Vector2(maxf(span.end.x - mid.x, mid.x - span.position.x), maxf(span.end.y - mid.y, mid.y - span.position.y))
	var view := get_viewport().get_visible_rect().size
	var pad_y := maxf(top_bar_bottom(), YARD_FIT_BOTTOM_PX)
	var usable := Vector2(maxf(view.x - 2.0 * YARD_FIT_SIDE_PX, 48.0), maxf(view.y - 2.0 * pad_y, 48.0))
	# Orthographic, width kept: `size` metres span view.x pixels, so a pixel is size / view.x metres both ways.
	var size := maxf(2.0 * half.x * view.x / usable.x, 2.0 * half.y * view.x / usable.y)
	return clampf(size / _normal_size, ZOOM_OUT_NEAR, ZOOM_OUT_CAP)

## The core cells' corners along the camera's right and up axes (the whole grid when it has no core).
func _yard_extent() -> Rect2:
	var right := _camera.global_basis.x
	var up := _camera.global_basis.y
	var cell_m: float = _data.cell_m
	var low := Vector2(INF, INF)
	var high := -low
	var cells: Array = []
	for cell: Vector2i in _data.by_cell:
		if _data.by_cell[cell].zone == "core": cells.append(cell)
	if cells.is_empty(): cells = _data.by_cell.keys()
	for cell: Vector2i in cells:
		var middle: Vector3 = _walk.point(cell)
		for corner: Vector3 in [Vector3(-0.5, 0, -0.5), Vector3(0.5, 0, -0.5), Vector3(-0.5, 0, 0.5), Vector3(0.5, 0, 0.5)]:
			var p := middle + corner * cell_m
			var q := Vector2(p.dot(right), p.dot(up))
			low = low.min(q)
			high = high.max(q)
	return Rect2(low, high - low) if low.x <= high.x else Rect2()

func set_review_overview(enabled: bool) -> void:
	# Review-only capture hook. Normal interaction retains the existing player-scale camera.
	if not _ready_sent: return
	_overview = enabled
	_controls.reset()
	if enabled:
		_focus = Vector3.ZERO
		_place_camera()
		var extent: Vector2 = Vector2(_data.grid_size)*_data.cell_m
		var box := AABB(Vector3(-extent.x*0.5,Cliff.LOWEST_Y,-extent.y*0.5),Vector3(extent.x,5.0-Cliff.LOWEST_Y,extent.y))
		var size := get_viewport().get_visible_rect().size
		CameraRules.fit(_camera,box,Rect2(Vector2(20,112),size-Vector2(40,172)))
		CameraRules.fit_ground_depth(_camera,Cliff.LOWEST_Y,5.0)
	else:
		_focus = _actor.position
		_place_camera()

## Plays `clip`, crossfading over `blend` s (C-606). With the pail in hand idle is its carry pose, and the run holds the
## arm in that pose.
func _play(clip: String, blend := MOTION_BLEND_S) -> void:
	if _carrying and clip == "idle": clip = PAIL_CARRY
	if _rig == null or clip == _clip: return
	_clip = clip
	_rig.hold_bones(_carry_arm if _carrying and clip == "run" else {})
	_rig.play_motion(clip, blend)

## C-606: the figure turns toward where the player faces at TURN_SPEED: the actor (what the walk, the key and the room
## read) still turns at once, the rig under it lags and catches up.
func _ease_turn(dt: float) -> void:
	if _rig == null: return
	var yaw := _actor.rotation.y
	if _turned_yaw != null: _turn_lag = wrapf(_turn_lag + angle_difference(yaw, _turned_yaw), -PI, PI)
	_turned_yaw = yaw
	_turn_lag = move_toward(_turn_lag, 0.0, TURN_SPEED * dt)
	_rig.rotation.y = PI + _turn_lag

func _build_ui() -> void:
	_canvas = CanvasLayer.new()
	_canvas.layer = 20
	add_child(_canvas)
	_controls = Controls.new()
	_canvas.add_child(_controls)
	_controls.movement_changed.connect(func(value: Vector2): _movement = value)
	_controls.zoom_changed.connect(zoom_by)
	_controls.tapped.connect(_on_tapped)
	_controls.recenter_requested.connect(func():
		if _actor != null:
			_focus = _actor.position
			_overview = false
			_place_camera())
	# C-604: the keys walk as the stick; on one's own farm they press the main key, tap the quick bar's tiles, the Bag end
	# and the phone button (a visited farm shows none of them).
	keys = PlayKeys.new()
	keys.name = "PlayKeys"
	keys.world = keys_reach_world
	keys.moved.connect(func(value: Vector2): _movement = value)
	keys.action.connect(func(down: bool): if _farming != null and (not down or keys_reach_world()): _farming.key_press(down))
	keys.slot.connect(func(index: int): if _farming != null and keys_reach_world(): _farming.key_slot(index))
	keys.bag.connect(func(): if _farming != null and keys_reach_farm(): _farming.key_bag())
	keys.phone.connect(func(): if _farming != null and keys_reach_farm(): _farming.key_phone())
	# C-828: Enter types in the farm's room chat, as at the pier (C-604)
	keys.chat.connect(func(): if visits != null and visits.chat != null and keys_reach_farm(): visits.chat.open_typing())
	add_child(keys)
	# Top bar (C-74; UI v3 since C-105, docs/design/ui-v3-2026-11-24 §4.1 / C-L2): over the scene, in glass (S-2), two
	# rows as the main HUD's (LOCK-06: the HUD row, the location chip under it). Row 1: a Ø36 glass Back in its 44 hit
	# area, the HUD avatar (C-H1, C-108: it opens the profile), and on one's own parcel its Energy (C-148) and coins
	# (C-59) in the C-H4 glass capsule at the right. Row 2: the parcel's name over its status in a glass capsule, as wide
	# as its lines. 12 from the screen's sides, safe top + 8.
	_header = HBoxContainer.new()
	_header.name = "TopBar"
	_header.theme = UiKit.theme()
	# C-186: the clay row (‹, avatar, Energy, tasks, coins) is 4 apart (S2) so it keeps inside a 360 screen (C-185 fig-03).
	_header.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
	_header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_header.offset_left = UiTokens.SIZE_SCREEN_EDGE - (HUD_BUTTON_W - UiTokens.SIZE_HUD_CLAY_BUTTON) * 0.5
	_header.offset_right = -UiTokens.SPACE_S4   # C-186: the coins capsule's clay edge 8 from the side
	_header.offset_top = UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top()
	_header.offset_bottom = _header.offset_top + UiTokens.SIZE_HUD_AVATAR_V3
	_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# C-633 (V-2185): the coins' text is picked again before each layout of the row (Energy or the task button shown
	# after the first save, the screen's width changed), so it always fits what the row leaves it.
	_header.pre_sort_children.connect(_refit_coins)
	_canvas.add_child(_header)
	var back := UiGlassButton.new(null, UiGlassButton.Glyph.BACK)
	back.name = "Back"
	back.tooltip_text = "Back"
	back.pressed.connect(_request_back)
	UiClay.round_button(back, HUD_BUTTON_W)   # C-186: a cream clay disc (C-185 §3.1 B)
	_header.add_child(back)
	_avatar = UiHudAvatar.new()
	_avatar.clay = true   # C-186: the cream clay rounded square, no empty ring (F-02)
	_avatar.pressed.connect(open_profile)
	_header.add_child(_avatar)
	# C-524 (SEN-Q-835 R3, D-1388 1A): the friends' unread dot at the avatar's top right; no key is added.
	FriendUi.Dot.new(FriendsService.service()).pin_to(_avatar)
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header.add_child(spacer)
	# One's own parcel: its coins (C-59, apart from the main farm's), since C-186 a cream clay capsule with the big coin
	# pressed on its left end (C-185 §3.1 A, attachment-1820), at the right. SEN-C-623: the shared capsule
	# (parcel_coins.gd); visiting, the same slot shows the visitor's own coins (design SEN-C-622 §3.4, owner SEN-Q-971).
	_coins_capsule = ParcelCoins.Capsule.new(visiting())
	_coins_capsule.text_of = coins_text   # C-633: the most exact text that fits the row
	_coins = _coins_capsule.label
	_coins_icon = _coins_capsule.icon
	_header.add_child(_coins_capsule)
	# Row 2 (C-186, C-185 §3.1 B): the address on one line in dark glass with the red pin, under the coins at the right;
	# no › (tapping it does nothing).
	_place_chip = PanelContainer.new()
	_place_chip.name = "Place"
	_place_chip.theme = UiKit.theme()
	_place_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place_chip.add_theme_stylebox_override(&"panel",
		UiClay.padded(UiClay.glass_dark(UiTokens.SIZE_HUD_PLACE_H * 0.5), UiTokens.SPACE_S4, 0.0))
	_place_chip.custom_minimum_size.y = UiTokens.SIZE_HUD_PLACE_H
	_place_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_place_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_place_chip.offset_top = _header.offset_bottom + UiTokens.SPACE_S2
	_place_chip.offset_bottom = _place_chip.offset_top + UiTokens.SIZE_HUD_PLACE_H
	_place_chip.offset_right = -UiTokens.SIZE_SCREEN_EDGE
	_canvas.add_child(_place_chip)
	var place_row := HBoxContainer.new()
	place_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place_row.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
	_place_chip.add_child(place_row)
	var pin := UiKit.icon(PIN_ICON, UiTokens.SIZE_HUD_PLACE_PIN)
	pin.name = "Pin"
	pin.modulate = UiTokens.COLOR_HUD_PIN
	pin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	place_row.add_child(pin)
	_title = UiKit.label("Dynamic farm", UiTokens.STYLE_TYPE_LABEL_ON_DARK)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.add_theme_font_override(&"font", UiKit.font(&"extrabold"))
	_title.add_theme_font_size_override(&"font_size", UiTokens.SIZE_HUD_PLACE_FONT)
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.custom_minimum_size.x = 0
	place_row.add_child(_title)
	_status = _title   # one line since C-186 (no separate status line)
	_fit_place_chip()
	# SEN-C-542 (SEN-Q-871 V2, LOCK-06 kept): in a team, the team pill and mic key under the place chip at the right, on
	# the scene's layer, not in the HUD rows; its tap on the pill opens Friends' team zone.
	_voice_row = VoiceUi.SceneRow.new(VoiceTeam.service(), _place_chip)
	_voice_row.connect(&"team_pressed", open_team)
	# C-828: in the farm's room the mic key stands in the chat dock; the row keeps the team pill alone meanwhile
	_voice_row.set("key_in_dock", func() -> bool: return visits != null and visits.chat != null and visits.chat.visible and visits.chat.has_mic())
	_canvas.add_child(_voice_row)
	_controls.top_exclusion_y = top_bar_bottom()
	_hint = UiKit.label("Art preview · Walk and explore", UiTokens.STYLE_CAPTION_B12, UiTokens.COLOR_SECONDARY)
	_hint.theme = UiKit.theme()
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_bottom = -12
	_hint.offset_top = -34
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.add_child(_hint)
	# The blueprint being placed (SEN-C-227 README §4 item 2): left under the avatar, the place chip's dark glass.
	_placing_chip = PanelContainer.new()
	_placing_chip.name = "PlacingChip"
	_placing_chip.theme = UiKit.theme()
	_placing_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_placing_chip.add_theme_stylebox_override(&"panel",
		UiClay.padded(UiClay.glass_dark(UiTokens.SIZE_HUD_PLACE_H * 0.5), UiTokens.SPACE_S4, 0.0))
	_placing_chip.custom_minimum_size.y = UiTokens.SIZE_HUD_PLACE_H
	_placing_chip.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_placing_chip.offset_left = UiTokens.SIZE_SCREEN_EDGE
	_placing_chip.offset_top = _header.offset_bottom + UiTokens.SPACE_S2
	_placing_chip.offset_bottom = _placing_chip.offset_top + UiTokens.SIZE_HUD_PLACE_H
	_placing_chip.visible = false
	_canvas.add_child(_placing_chip)
	var placing_row := HBoxContainer.new()
	placing_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	placing_row.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
	_placing_chip.add_child(placing_row)
	var roll := UiKit.icon(BLUEPRINT_ICON, 24)
	roll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	placing_row.add_child(roll)
	_placing_name = UiKit.label("", UiTokens.STYLE_TYPE_LABEL_ON_DARK)
	_placing_name.name = "PlacingName"
	_placing_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_placing_name.add_theme_font_override(&"font", UiKit.font(&"extrabold"))
	_placing_name.add_theme_font_size_override(&"font_size", UiTokens.SIZE_HUD_PLACE_FONT)
	placing_row.add_child(_placing_name)

## The place capsule as wide as its longer line (name or status), at most the screen less its 12 sides; past that
## the lines cut with … (a Label that may cut asks for no width of its own, so the width is measured here).
func _fit_place_chip() -> void:
	if _place_chip == null or not is_inside_tree(): return
	var widest := 0.0
	if not _title.text.is_empty():
		var font := _title.get_theme_font(&"font")
		widest = font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _title.get_theme_font_size(&"font_size")).x
	var box := _place_chip.get_theme_stylebox(&"panel")
	var sides := box.get_margin(SIDE_LEFT) + box.get_margin(SIDE_RIGHT) if box != null else 0.0
	sides += UiTokens.SIZE_HUD_PLACE_PIN + UiTokens.SPACE_S2
	var room := get_viewport().get_visible_rect().size.x - UiTokens.SIZE_SCREEN_EDGE * 2.0 - sides
	_title.custom_minimum_size.x = ceilf(minf(widest, maxf(0.0, room)))
	_place_chip.offset_left = _place_chip.offset_right - _place_chip.get_combined_minimum_size().x

## SEN-C-542 (V-2255): the top of the farm from the place chip down: the team pill and mic key (in a team), then the
## guide bar under them (the visit notice under both, place_notice); the invite card takes the guide's place while it
## is up, and the guide comes back when it goes.
func _place_guide() -> void:
	if _farming == null or visiting() or not is_instance_valid(_voice_row): return
	var top := top_bar_bottom() + UiTokens.SPACE_S5
	var under: float = _voice_row.call("card_top_under")
	_farming.tip_top = maxf(top, under)
	_farming.tip_yield = bool(_voice_row.call("holds_card"))
	_farming.place_tip()

## Where the top bar ends (its second row's bottom, a 34 two-line capsule), in canvas units: the world's touches start
## under it and the farming tip sits under it.
func top_bar_bottom() -> float:
	return UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top() + UiTokens.SIZE_HUD_AVATAR_V3 + UiTokens.SPACE_S2 + PLACE_ROW_H \
		+ UiTokens.SPACE_S2

## Top system inset (status bar, notch) in UI units; 0 on desktop (as P0Ui.safe_top).
func _safe_top() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).y

# ---------------------------------------------------------------- farm visits (C-392 the owner's side, C-391 the visitor's)
## Signed in (the farm's ApiClient with a token, not the development local save), the farm's room (C-390) and the others
## in it, joined once the scene is up (_process). On one's own parcel, its own visitor room (C-392); visiting, the room
## the visit's view named (C-391), whose end (refused at the door, the visit ended) goes back to the map, which says why.
## No account, no room: the farm is the player's alone. Tests hand in a connection (`o`, its socket replaced), which is
## attached and not started.
func _build_visits(store: Variant, o: P0Online = null) -> void:
	if visits != null: return
	if o == null and bool(ProjectSettings.get_setting(LOCAL_SAVE_SETTING, false)): return
	var client = _args.get("client", store.get("client") if store is Object and "client" in store else null)
	if visiting() and not (client is ApiClient):   # the visit's store is the view, not the server: the app's sign-in
		var net := get_tree().root.get_node_or_null("Net")
		client = net.client if net != null and net.get("client") is ApiClient else null
	if not (client is ApiClient): client = null
	if o == null and (client == null or not RoomOnline.can_join(client)): return
	var room := str(_args.visit.get("room", "")) if visiting() \
		else RoomOnline.farm_room(str(_data.dataset_version), str(_data.block_id))
	if room == "": return
	var v: Node = FarmRoom.new()
	add_child(v)
	# The names over the scene, under the top bar and the farm's keys; the notices under the top bar (D-819 4D). The room's
	# metres start at the grid's corner (C-391#8, C-392#10).
	v.setup(self, _canvas, _controls.get_index() + 1, top_bar_bottom() + UiTokens.SPACE_S5 + UiTokens.SIZE_TOAST_MIN_H,
		client if o == null else null, room, FarmRoom.corner(_walk), _args.visit if visiting() else {})
	# C-402 (4D, V-1436): the visit notice, a pill where the guide bar starts, and under the bar while it shows.
	v.place_notice(top_bar_bottom() + UiTokens.SPACE_S5, ([_farming.guide_card()] if _farming != null else [])
		+ ([_voice_row.call("toast_below")] if _voice_row != null else []))   # SEN-C-542 (3C): under the team row
	v.source = _visit_state
	v.chat.team = VoiceTeam.service()   # C-828: the dock's mic key
	v.emotes.self_rig = _rig   # C-398: the hop of the player's own emotes
	v.emotes.emoted.connect(_on_emote)
	if o != null: v.attach(o, SafetyApi.new(client))
	if visiting(): v.ended.connect(_visit_ended)
	visits = v

## SEN-C-598: the visitor's own phone button over the farm's room (its names, emotes and notices), its tip where the guide
## bar would start; it steps aside under the room's name card and drawers (_process).
func _build_phone_key() -> void:
	phone_key = PhoneKey.new()
	_canvas.add_child(phone_key)
	phone_key.place_tip(top_bar_bottom() + UiTokens.SPACE_S5,
		[_voice_row.call("toast_below")] if _voice_row != null else [])   # SEN-C-542 (3C): under the team row
	phone_key.show_arg(_args.get(PhoneKey.ARG))

## C-828: the farm's room chat dock steps down: a page over the farm (the profile), a placement or Move, the arrange mode,
## the book, the cottage.
func chat_hidden() -> bool:
	return profile_open() or _placement != null or _arrange != null or book_open() or _in_cottage or _cottage_opening

## C-398: the player's own figure on the screen (the emote ring's self tap and where it opens).
func self_box() -> Rect2:
	if _actor == null or _camera == null: return Rect2()
	return Emotes.figure_box(_camera, _actor.global_position, _rig)

## C-398 (C-394, D-819 图 3): whether the emote ring may open or stay open: in the farm's room, the farm up and read,
## the player standing (no stick, route, labour or Wave's step), nothing over the farm (a placement, the arrange mode,
## the book, bag, phone or Energy card, the profile, a name card or its drawers), not leaving or in the cottage.
func can_emote() -> bool:
	if visits == null or _failed or _suspended or _back_sent or not _ready_sent or _farming == null or not _farming.loaded(): return false
	if _in_cottage or _cottage_opening or _placement != null or _arrange != null or book_open() or profile_open(): return false
	if _farming.held or _farming.bag_open() or _farming.phone_open() or _farming.energy_modal != "" or visits.is_open(): return false
	if phone_key != null and phone_key.phone_open(): return false
	return _movement.is_zero_approx() and _route.is_empty() and _labour_left <= 0.0 and _clip != "run"

## C-604: whether the keyboard reaches the farm's own controls (B, Tab): the farm up, in front, nothing of the scene's
## over it (a placement, the arrange mode, the book, the profile, a name card or its drawers), not leaving or in the cottage.
func keys_reach_farm() -> bool:
	if _failed or _suspended or _back_sent or not _ready_sent or not _focused or stall_open(): return false
	if _in_cottage or _cottage_opening or _placement != null or _arrange != null or book_open() or profile_open(): return false
	return visits == null or not visits.is_open()

## C-604: ... and the world (the walk, the main key, the quick bar): no bag, phone or Energy card over it either, as their
## scrims stop a finger; visiting, the visitor's own phone neither (SEN-C-643).
func keys_reach_world() -> bool:
	if not keys_reach_farm(): return false
	if phone_key != null and phone_key.phone_open(): return false
	return _farming == null or not (_farming.bag_open() or _farming.phone_open() or _farming.energy_modal != "")

## C-398: the player's own emote went (the ring's key): Wave plays the rig's clip (the others hop, farm_room.gd's layer).
func _on_emote(kind: String) -> void:
	if kind != "wave": return
	_wave_left = OnlineCrowd.EMOTE_WAVE_S
	_put_pail_away()   # C-606: waved with an empty hand
	_play("emote_wave")

## Where the player is (scene metres; farm_room.gd turns them into the room's) and what they do, as the others see it.
func _visit_state() -> Dictionary:
	return {"position": _actor.position, "yaw": atan2(_facing.x, _facing.z), "action": "run" if _clip == "run" else "idle"}

## Screen point (canvas units) of `world` raised by `lift` metres: where a float or an item flight starts.
func screen_point(world: Vector3, lift := 0.0) -> Vector2:
	if _camera == null: return get_viewport().get_visible_rect().size * Vector2(0.5, 0.42)
	return _camera.unproject_position(world + Vector3(0, lift, 0))

func player_position() -> Vector3:
	return _actor.position if _actor != null else Vector3.ZERO

## SEN-C-509 (owner's C-497#4 question 6): the internal test package's debug coins button (DEBUG_COINS_SETTING, set only in
## that package by tools/android/dynamic_farm_export.py; the release package refuses it at staging and readback). On one's
## own parcel: a press adds DEBUG_COINS through the farm's own command, so the wardrobe shop can be tried at once. Only the
## internal test server takes the command (DYNAMIC_FARM_DEBUG_COINS=1); production answers 403.
## SEN-C-722 (SEN-C-544#81): it sat under the place chip, on the team row's mic key. Now on the phone button's row, just
## left of it (_place_debug_coins): far under the top bar, the team row and the guide bar, over the action keys. It is the
## canvas's lowest control over the world's touches, so every game control and card (the invite card, the phone, the bag,
## the drop-down) draws over it and takes its taps first.
func _add_debug_coins() -> void:
	if not bool(ProjectSettings.get_setting(DEBUG_COINS_SETTING, false)) or _farming == null or visiting(): return
	_debug_coins = Button.new()
	_debug_coins.name = "DebugCoins"
	_debug_coins.text = "+%d" % DEBUG_COINS
	_debug_coins.theme = UiKit.theme()
	_debug_coins.focus_mode = Control.FOCUS_NONE
	var face := UiClay.padded(UiClay.face(UiTokens.SIZE_HUD_CLAY_RADIUS), UiTokens.SPACE_S4, 0.0)
	for state: StringName in [&"normal", &"hover", &"focus", &"disabled"]: _debug_coins.add_theme_stylebox_override(state, face)
	_debug_coins.add_theme_stylebox_override(&"pressed", UiClay.padded(UiClay.face_pressed(UiTokens.SIZE_HUD_CLAY_RADIUS), UiTokens.SPACE_S4, 0.0))
	for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color"]:
		_debug_coins.add_theme_color_override(state, UiTokens.COLOR_HUD_CLAY_INK)
	_debug_coins.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_debug_coins.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_debug_coins.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_debug_coins.pressed.connect(add_debug_coins)
	_canvas.add_child(_debug_coins)
	_canvas.move_child(_debug_coins, _controls.get_index() + 1)
	# It follows the phone button wherever the farm's _place_bar puts it: its first, deferred layout (V-2622: a phone opens
	# the farm at its final size and never resizes, so following only the screen's size left the button where the
	# phone button was before that layout, on the quick bar) and every later one (screen size, safe area).
	if _farming.phone_button != null: _farming.phone_button.item_rect_changed.connect(_place_debug_coins)
	_place_debug_coins()

## The debug coins button on the phone button's row, SPACE_S2 left of its 44 hit area (both anchored bottom right).
func _place_debug_coins() -> void:
	if not is_instance_valid(_debug_coins) or _farming == null or _farming.phone_button == null: return
	var phone: Control = _farming.phone_button
	_debug_coins.offset_right = phone.offset_left - UiTokens.SPACE_S2
	_debug_coins.offset_left = _debug_coins.offset_right - _debug_coins.get_combined_minimum_size().x
	_debug_coins.offset_bottom = phone.offset_bottom
	_debug_coins.offset_top = phone.offset_bottom - maxf(UiTokens.SIZE_TOUCH_MIN, phone.offset_bottom - phone.offset_top)

## The debug coins button's press (SEN-C-509): one `debug_coins` command; the reply's coins roll in the capsule as any
## save's. Off while a command is on its way; a refusal shows the farm's usual toast.
func add_debug_coins() -> void:
	if _farming == null or _farming.busy or _debug_coins == null or _debug_coins.disabled: return
	_debug_coins.disabled = true
	await _farming.send({"type": "debug_coins", "amount": DEBUG_COINS})
	if is_instance_valid(_debug_coins): _debug_coins.disabled = false

## C-391: another player's farm, visited (setup's `visit`, never with `own_parcel`).
func visiting() -> bool:
	return _args.get("own_parcel") != true and _args.get("visit") is Dictionary and not (_args.visit as Dictionary).is_empty()

func _visit_ended(line: String) -> void:
	Visit.leave_notice(line)
	_request_back()

## A tap picks an outer object under it (C-60), else the ground cell, for the main key; C-619: a tap on the one already
## picked does it (ParcelFarming.tap); a quick second tap in the same place is on what the first one was on (RETAP_MS).
func _on_tapped(at: Vector2) -> void:
	if _farming == null or not _ready_sent or _camera == null or not _farming.loaded(): return
	var now := Time.get_ticks_msec()
	if not _last_tap.is_empty() and now - int(_last_tap.ms) <= RETAP_MS and at.distance_to(_last_tap.at) < RETAP_PX:
		_last_tap.ms = now
		_farming.tap(_last_tap.cell, _last_tap.from, _last_tap.dir)
		return
	_last_tap = {}
	var from := _camera.project_ray_origin(at)
	var dir := _camera.project_ray_normal(at)
	var hit = Plane(Vector3.UP, 0.0).intersects_ray(from, dir)
	# C-398: a tap on the player's own figure opens the emote ring (walking, busy or under a card it does not)
	# (C-733: not when another player's name or figure in front is under the tap: the pick below opens their card)
	if visits != null and can_emote() and visits.emote_tap(self_box(), at, _controls.tap_end, _controls.tap_held_ms,
			_camera.global_position.distance_to(_actor.global_position)): return
	if visits != null and visits.pick(at): return   # C-392 / C-391: another player's name card took the tap (R5)
	if _door != null and _door.tap(at, from, dir): return
	if _stall_key != null and _stall_key.tap(at, from, dir): return   # SEN-C-778
	if _workshops != null and _workshops.tap(at, from, dir): return
	var cell: Vector2i = _walk.cell_at(hit) if hit is Vector3 else Vector2i(-1, -1)
	_last_tap = {"at": at, "ms": now, "cell": cell, "from": from, "dir": dir}
	_farming.tap(cell, from, dir)

func _request_back() -> void:
	if _back_sent: return
	_back_sent = true
	end_placement()
	end_arrange()
	close_book()
	_movement = Vector2.ZERO
	_controls.reset()
	back_requested.emit()

func is_back_navigation_locked() -> bool:
	if close_modal(): return true
	_request_back()
	return true

## Closes the page on top of the profile (the profile last), else the farming UI's open drawer (the bag), Energy
## card / panel or phone (C-107); false when none was open.
func close_modal() -> bool:
	# SEN-C-778: the home stall's panel first (it is over everything of the farm's).
	if stall_open():
		if not _stall.step_back(): _stall.close()
		return true
	if is_instance_valid(_profile):
		_profile.back()
		return true
	if phone_key != null and phone_key.close_phone(): return true   # SEN-C-598: the visitor's phone
	if visits != null and visits.back(): return true   # C-392 / C-391: a name card, the people drawer or Block / Report
	if visits != null and visits.fold_emotes(): return true   # C-398: the emote ring folds first
	# C-228: Back in a placement goes back to the book (as Cancel), Back in the book closes it (C-302: the bag).
	# C-229: Back in a move's preview goes back to the arrange mode; there it folds the card, then ends the mode.
	if _placement != null:
		cancel_placement()
		return true
	if close_book(): return true
	if _arrange != null:
		if not _arrange.back(): end_arrange()
		return true
	return _farming != null and (_farming.close_energy() or _farming.close_lock() or _farming.close_bag() or _farming.close_phone())

## The profile over the parcel (C-108; C-85 ①: the HUD avatar opens it): the parcel's HUD hides and its touches stop
## until it closes; Settings and the dressing room open from it (parcel_profile.gd). The player stops where they are.
func open_profile() -> Control:
	# A profile still fading out (MS-21) is still on its pages and its locale: a new one waits for it to go.
	if is_instance_valid(_profile) or is_instance_valid(_profile_leaving) or _suspended or _back_sent: return null
	end_placement()
	end_arrange()
	close_book()
	if not _route.is_empty(): _end_route("cancelled")
	_movement = Vector2.ZERO
	_controls.reset()
	if _farming != null:
		_farming.close_energy()
		_farming.close_bag()
		_farming.close_phone()
		if _farming.drop_down != null: _farming.drop_down.fold()
	if phone_key != null: phone_key.close_phone()
	if visits != null: visits.close()
	_profile_layer = CanvasLayer.new()
	_profile_layer.name = "ProfileLayer"
	_profile_layer.layer = PROFILE_LAYER
	add_child(_profile_layer)
	# MS-21 (C-185 §4, C-211): the profile fades in over the parcel (160); the parcel's HUD goes once it is covered.
	_profile = ProfileWarmup.profile().open(_profile_layer, Vector3.ZERO, profile_home(), true)
	_profile.closed.connect(_profile_closed)
	# C-243: Settings › Delete account on the parcel: back to the map, which shows the sign-in panel.
	_profile.account_deleted.connect(_request_back)
	_profile.signed_out.connect(_request_back)   # C-293: Settings › Sign out, likewise
	_profile.tree_exited.connect(_profile_layer.queue_free)   # its layer goes when its pages have faded out
	_controls.process_mode = Node.PROCESS_MODE_DISABLED
	var profile := _profile
	get_tree().create_timer(UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS)).timeout.connect(func():
		if is_instance_valid(profile) and profile == _profile: _canvas.visible = false)
	return _profile

func profile_open() -> bool: return is_instance_valid(_profile) and not _profile.is_closing()

## SEN-C-542 (3A): the team pill: the profile, and Friends with its team zone over it.
func open_team() -> void:
	var p := open_profile()
	if p != null: p.call("open_friends")

func _profile_closed() -> void:
	_profile_leaving = _profile
	_profile = null
	_profile_layer = null
	_controls.process_mode = Node.PROCESS_MODE_INHERIT
	_controls.reset()
	if not _suspended: _canvas.visible = true

## `My farm` on the profile: one's own parcel, its name and what grows there (the main farm's line: `Carrots ready to
## harvest`, `Carrots ready in 3h 32m`); the card closes the profile, back on the parcel. None on a preview.
func profile_home() -> Dictionary:
	if _args.get("own_parcel") != true or _data.is_empty(): return {}
	var status := home_status(_farming.farm if _farming != null else {}, _farming.server_now() if _farming != null else 0)
	return {"name": _data.address if not str(_data.get("address", "")).is_empty() else str(_data.get("name", "")),
		"status": status.text, "ready": status.ready, "pressed": Callable(),
		"farm": _farming.farm if _farming != null else {}}   # SEN-C-754: the profile's skills

## The earliest crop on the parcel, as the main farm's profile words it (P0ProfilePage._farm_status); "" with none.
static func home_status(farm: Dictionary, now_ms: int) -> Dictionary:
	var ready := ""
	var best := INF
	var growing := ""
	for cell in farm.get("crops", {}):
		var c: Dictionary = farm.crops[cell]
		# A dry crop (C-151) is not growing: its ripe_at is NEVER, and the main farm leaves an unwatered plot out too.
		if ParcelFarm.is_dry(c): continue
		var left := float(int(c.get("ripe_at", 0)) - now_ms)
		if left <= 0.0:
			if ready == "": ready = str(c.get("crop", ""))
		elif left < best:
			best = left
			growing = str(c.get("crop", ""))
	if ready != "": return {"text": "%s ready to harvest" % P0Logic.plural(_crop_name(ready)), "ready": true}
	if growing != "": return {"text": "%s ready in %s" % [P0Logic.plural(_crop_name(growing)), P0Logic.span(best)], "ready": false}
	return {"text": "", "ready": false}

static func _crop_name(id: String) -> String:
	var n := ParcelItems.name_of(id)
	return n if n != "" else id.trim_prefix("crop_").capitalize()

func suspend() -> void:
	if _suspended: return
	_release_parcel_aa()
	_suspended = true
	if _farming != null: _farming.mark_away()   # SEN-C-829: off the farm from now
	end_placement()
	end_arrange()   # SEN-C-800 (README §4): leaving for another page lets an unsaved draft go
	close_book()
	if stall_open(): _stall.close()   # SEN-C-778: the home stall's panel does not wait under another page
	if not _route.is_empty(): _end_route("cancelled")
	_labour_left = 0.0
	_dig_step_left = 0.0
	_put_pail_away(true)
	_put_tools_away()
	_movement = Vector2.ZERO
	_controls.reset()
	_canvas.visible = false
	if is_instance_valid(_profile_layer): _profile_layer.visible = false
	if visits != null: visits.hold()   # C-392: out of the farm's room until it comes back (the cottage over it)
	if ambience != null: ambience.set_level(0.0)   # SEN-C-812: the cottage or the dressing room over it: out over 150 ms
	visible = false
	if _environment != null:
		_saved_environment = _environment.environment
		_environment.environment = null
	process_mode = Node.PROCESS_MODE_DISABLED

func resume() -> void:
	if not _suspended: return
	if _environment != null: _take_parcel_aa()
	process_mode = Node.PROCESS_MODE_INHERIT
	_suspended = false
	_back_sent = false
	visible = true
	# Back from the dressing room: the profile is still over the parcel, its HUD stays hidden under it.
	_canvas.visible = not profile_open()
	if is_instance_valid(_profile_layer): _profile_layer.visible = true
	if _environment != null: _environment.environment = _saved_environment
	if _camera != null: _camera.make_current()
	if visits != null: visits.release()
	if ambience != null: ambience.set_level(1.0)   # SEN-C-812: back on the farm, in again
	_movement = Vector2.ZERO
	_controls.reset()
	# C-224: back from the cottage, whose commands moved the save on.
	if _in_cottage:
		_in_cottage = false
		if _farming != null: _farming.reload()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		_movement = Vector2.ZERO
		if _controls != null: _controls.reset()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
	elif what == NOTIFICATION_PREDELETE and not _unplaced.is_empty():
		LayoutJob.free_laid(_unplaced)
	elif what == NOTIFICATION_PREDELETE and _task >= 0:
		# Gone while the layout is worked out (Back, Retry): its task is left to finish, and the ground it made freed then.
		LayoutJob.orphan(_task, _task_out)
		_task = -1

func _fail(message: String) -> void:
	if _failed: return
	_failed = true
	_movement = Vector2.ZERO
	_status.text = message
	_fit_place_chip()
	preview_error.emit(message)

func _on_viewport_resized() -> void:
	_fit_place_chip()
	_normal_size = CameraRules.close_view_size(get_viewport().get_visible_rect().size) * CameraRules.P0_VIEW_K
	if _overview and _ready_sent:
		set_review_overview(true)
	else:
		_place_camera()
