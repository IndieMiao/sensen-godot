extends SceneTree
## C-34 in the real scene, on the local save: one press each clears, tills and sows; the
## carrot waits 60 s; harvest fills the bag; the three refusals show on the key; reopening
## keeps everything and grants nothing. C-73: a press first walks the player beside the cell,
## faces it and plays the labour clip; the result shows as the clip ends; a cell with nowhere to
## stand says so and sends nothing; the stick cancels a walk; the parcel stays covered until the
## save is applied. C-33: opening the house placement gives up a press still walking. C-114: Build pops the
## cottage in with dust round it; reopening shows it still, without dust. C-138: the carrot's stage and the dry soil block
## are drawn; the development switch draws the soil wet. C-136: a claim made on an older dataset opens on the
## server save once the enter request names the opened farm's dataset (Q-168), the lost first try included. C-113: with
## the map on r8, an r6 home opens its r6 farm and its enter names r6 (Q-172: not moved); an r4 home opens in r8 and its
## enter names r8 (moved, Q-168). C-151: Build Well, dry carrots that do not grow, Fill at the well for 2 Energy, Water
## three cells from one pail (wet soil, growing from then), Pail empty for the fourth until the pail is filled again.
## C-152: at Lv1 one well stands, a spare well blueprint's card reads Farm Lv3 needed; at Lv3 the book offers the second and the
## Energy chip tops at 220. C-171: beside the coop's feeder a tapped cell with a step to do keeps its key (the well's Fill, a
## free cell's Till); untapped, or tapped on a cell with nothing to do, the key feeds. C-192: at the barn's feeder the key
## shows whole: `Need 2 more Carrot` too wide for it reads `Need 2 more` (the tap's toast keeps the sentence); with the
## ground full (2, SEN-Q-282) it reads `Cows are fed` while neither milk is given yet and `Pick up milk first` once they
## lie there; milk laid while the app was closed is picked up on the first walk up to it after a cold start.
## C-141: crop sway is on; walking into the ripe carrot with the stick shakes it once, away from the player; standing in
## it shakes nothing more; the shake ends 1.2 s on.
## C-265: a still field is not redrawn; a change to the save or a carrot's next stage redraws it.
## C-307: the entry sends the yard map, kept with the save; ten days on, the entry brings what came up, drawn in its own
## layer, the solid ones blocking the walk and building spots; the key clears one (`clear_wild`) for its role's drop;
## a refresh due while the farm is open is settled on the device as the next entry settles it. C-345: saplings, young
## trees and fallen branches are SEN-C-308's models in vertex colours; a cell keeps one species as its tree grows.
## C-604: a computer's keyboard on one's own farm: D walks and its release stops; 1 taps the Seeds end (the bag opens);
## with the bag open W walks no one; B closes and opens the bag, Esc closes it as Android Back and the farm stays; Tab
## opens the phone and closes it; Space presses the main key and lets go; Esc with nothing open leaves the farm.
## C-407 (V-1458): the owner's room joined on this farm (a scripted connection): the visit notice and Block / Report's
## toast sit under the real guide bar (guide_card()), one at a time.
## Run in the private preview project (README), optionally
## with `-- <farm.json> ...` (CI passes the r4 fixtures): the first file is used; default p-3139010, the parcel CI runs
## (C-357: the synthetic fixture's whole grid is walking reserve, so nothing wild stands round its yard for C-287 to teach).
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const DEFAULT_FARM := "res://tests/dynamic_farm/fixtures/r4/p-3139010.json"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Proxy = preload("res://modules/dynamic_farm/farm_prop_proxy.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const Regrow = preload("res://modules/dynamic_farm/parcel_regrow.gd")
const WildArt = preload("res://modules/dynamic_farm/parcel_wild_art.gd")
const Kit = preload("res://modules/dynamic_farm/parcel_fieldkit.gd")
## Pixels the quick bar's global rect may sit off its rest after M-16's slide back (C-147). Control only refreshes its
## cached global transform when the position moves by more than is_equal_approx (relative 1e-5, about 0.006 px at
## y 600), so a tween's last sub-0.006 px step leaves get_global_rect() one frame behind, for good. Far below the
## 24 px slide (UiMotion.BAR_HIDE_Y) the assertion has to catch.
const BAR_REST_TOLERANCE_PX := 0.1
## C-606: the drawn right hand never moves faster than this (m/s, in the rig's space): the run swings it up to about 4,
## a crossfade from one clip to the next up to about 3; a cut moves it 0.15 to 0.35 m in a frame (tens of m/s headless).
const HAND_SPEED_MAX := 8.0
var checks := 0
var failures := 0
var raw: Dictionary
var dir := ""
var shift := [0]
var scene

## Fails the first `failures` entries like a dropped connection, then answers from the local save.
class FlakyStore extends RefCounted:
	var inner: RefCounted
	var failures := 0
	var calls := 0
	var first_call_ready := false
	var covered_at_call := false
	var scene: Node
	func _init(p_inner: RefCounted, p_failures: int) -> void:
		inner = p_inner
		failures = p_failures
	func enter() -> Dictionary:
		if calls == 0 and scene != null:
			first_call_ready = scene._ready_sent
			covered_at_call = scene.get_node("ParcelFarming")._cover.visible
		calls += 1
		if failures > 0:
			failures -= 1
			return {"ok": false, "code": "NETWORK", "index": 0}
		return inner.enter()
	func send(base_version: int, commands: Array) -> Dictionary: return inner.send(base_version, commands)

## C-136 stand-in for the server's /parcels/mine endpoints holding the player's claim on an older dataset: an enter
## naming a dataset moves the claim to it (Q-168 rebase; the cell progress is gone, the bag kept); anything else answers
## the claim as it is. The first `drop` requests are lost like a dropped connection.
class OldClaimServer extends RefCounted:
	var block_id: String
	var dataset: String
	var farm: Dictionary
	var drop := 0
	var enters: Array = [] # Bodies of the enter requests that reached the server, lost ones included.
	func handle(method: String, url: String, _headers: PackedStringArray, body: String) -> ApiClient.Response:
		var data = JSON.parse_string(body) if not body.is_empty() else {}
		if method == "POST" and url.ends_with("/parcels/mine/enter"):
			enters.append(data)
			if data is Dictionary and data.get("dataset_version") is String: dataset = data.dataset_version
		if drop > 0:
			drop -= 1
			return ApiClient.Response.new(false, 0, {}, "transport error")
		return ApiClient.Response.new(true, 200, {"granted": false, "server_time": int(Time.get_unix_time_from_system() * 1000.0),
			"parcel": {"parcel_id": block_id, "dataset_version": dataset, "farm_version": 5, "farm": farm}})

## C-604: the router as the map uses it, for Esc: the farm on top, and Android Back asks it to close a layer or leave.
class BackRouter extends Node:
	var top: Node
	func top_instance() -> Node: return top
	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_GO_BACK_REQUEST and top != null: top.is_back_navigation_locked()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	raw = JSON.parse_string(FileAccess.get_file_as_string(args[0] if not args.is_empty() else DEFAULT_FARM))
	dir = "user://test_parcel_farming_scene_%d" % Time.get_ticks_usec()
	await _first_visit()
	await _reopen()
	await _placement_takes_over()
	await _house_pops_once()
	await _placement_turns()
	await _energy_short_and_rest()
	await _energy_comes_back()
	await _watering_loop()
	await _level_wells()
	await _feeder_yields_to_tapped_cell()
	await _barn_key_and_cold_milk()
	await _older_dataset_claim()
	await _release_named_on_enter()
	await _regrowth()
	await _keyboard()
	await _music()
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("PARCEL_FARMING_SCENE checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _regrowth() -> void:
	var own_dir := dir + "_regrow"
	var store := LocalStore.new(raw.block_id, own_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var farming := await _open(store)
	var yard := Regrow.map_of(farming._data, farming._path, farming._core_plan.layout)
	var saved: Dictionary = store._load().farm
	_check(saved.get("yard") == yard, "regrowth: the entry keeps the yard map")
	_check(saved.has("regrow") and saved.get("wild", {}).is_empty(), "regrowth: the first entry only notes the period")
	scene.queue_free()
	await process_frame
	shift[0] += 10 * 86400000
	farming = await _open(store)
	var wild: Dictionary = farming.farm.get("wild", {})
	_check(wild.size() >= 20, "regrowth: ten days away bring things up (%d)" % wild.size())
	_check(farming._wild_items.size() == wild.size() and farming._wild_root.get_child_count() > 0, "regrowth: drawn in their own layer")
	_regrowth_art(farming, wild)
	var solid: Dictionary = farming.wild_solid_cells()
	_check(not solid.is_empty(), "regrowth: some block the way")
	var blocked := 0
	for at: Vector2i in solid:
		if not scene._walk.clear_position(scene._walk.point(at)): blocked += 1
	_check(blocked == solid.size(), "regrowth: the solid ones block the walk (%d of %d)" % [blocked, solid.size()])
	var cells: Dictionary = farming.obstacle_cells()
	_check(wild.keys().all(func(k): return cells.has(ParcelFarm.parse_key(k))), "regrowth: no building goes on them")
	var key: String = wild.keys()[0]
	var kind: String = wild[key].k
	farming.pick(ParcelFarm.parse_key(key))
	for _i in 3: await process_frame
	var command: Dictionary = farming.current.get("command", {})
	_check(command == {"type": "clear_wild", "cell": key, "kind": kind}, "regrowth: the key clears it: %s" % [command])
	_check(farming.verb_label(farming.current) in ["Pull", "Chop", "Break"], "regrowth: the key reads %s" % farming.verb_label(farming.current))
	var role: String = farming.wild_role(kind)
	var drop := ParcelFarm.clear_drop(farming.rules, role)
	var before := int(farming.farm.bag.get(drop.item, 0))
	var result: Dictionary = await farming.send(command)
	_check(result.get("ok", false) and not farming.farm.wild.has(key) and not farming._wild_items.has(ParcelFarm.parse_key(key)),
		"regrowth: cleared and gone from the art")
	_check(int(farming.farm.bag.get(drop.item, 0)) == before + int(drop.amount), "regrowth: %s gives %s" % [kind, drop.item])
	# A period passes with the farm open: the device settles it; the next entry settles the same.
	var at := int(farming.farm.regrow.at)
	farming._clock_offset_ms += 8 * 3600000
	var deadline := Time.get_ticks_msec() + 3000
	while int(farming.farm.regrow.at) == at and Time.get_ticks_msec() < deadline: await process_frame
	_check(int(farming.farm.regrow.at) == at + 1, "regrowth: the open farm settles the next period")
	var local: Dictionary = farming.farm.get("wild", {}).duplicate(true)
	_check(farming._wild_items.size() == local.size(), "regrowth: and draws it")
	scene.queue_free()
	await process_frame
	shift[0] += 8 * 3600000
	farming = await _open(store)
	_check(farming.farm.get("wild", {}) == local, "regrowth: the entry's settlement is the device's")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(own_dir): DirAccess.remove_absolute(own_dir.path_join(name))
	DirAccess.remove_absolute(own_dir)

func _keyboard() -> void:
	var own_dir := dir + "_keys"
	var store := LocalStore.new(raw.block_id, own_dir)
	var farming := await _open(store)
	var router := BackRouter.new()
	router.top = scene
	var real_router := RouterFixture.install(root, router)
	var deadline := Time.get_ticks_msec() + 10000
	while not (farming.loaded() and farming._bar.is_visible_in_tree()) and Time.get_ticks_msec() < deadline: await process_frame
	farming._tip.tapped.emit()
	var from: Vector3 = scene._walk.position
	Keys.push(root, KEY_D, true)
	for _i in 12: await process_frame
	var walked: float = scene._walk.position.distance_to(from)
	Keys.push(root, KEY_D, false)
	await process_frame
	from = scene._walk.position
	for _i in 3: await process_frame
	_check(walked > 0.2 and scene._movement == Vector2.ZERO and scene._walk.position.distance_to(from) < 0.01,
		"keys: D walks the player (%.2f m) and its release stops them" % walked)
	Keys.tap(root, KEY_1)
	await process_frame
	_check(farming.bag_open(), "keys: 1 taps the Seeds end, the bag opens")
	from = scene._walk.position
	Keys.push(root, KEY_W, true)
	for _i in 6: await process_frame
	Keys.push(root, KEY_W, false)
	_check(scene._walk.position.distance_to(from) < 0.01, "keys: with the bag open W walks no one")
	Keys.tap(root, KEY_B)
	await process_frame
	var closed: bool = not farming.bag_open()
	Keys.tap(root, KEY_B)
	await process_frame
	_check(closed and farming.bag_open(), "keys: B closes the bag and opens it again")
	Keys.tap(root, KEY_ESCAPE)
	await process_frame
	_check(not farming.bag_open() and not scene._back_sent, "keys: Esc closes the bag as Android Back; the farm stays")
	Keys.tap(root, KEY_TAB)
	await process_frame
	var phoned: bool = farming.phone_open()
	Keys.tap(root, KEY_TAB)
	await process_frame
	_check(phoned and not farming.phone_open(), "keys: Tab opens the phone, again closes it")
	var presses := []
	farming._key.pressed_down.connect(func(): presses.append("down"))
	farming._key.released.connect(func(): presses.append("up"))
	Keys.push(root, KEY_SPACE, true)
	var held: bool = farming._key.is_held()
	Keys.push(root, KEY_SPACE, false)
	_check(held and presses == ["down", "up"] and not farming._key.is_held(), "keys: Space presses the main key and lets go (%s)" % [presses])
	deadline = Time.get_ticks_msec() + 15000
	while (farming.busy or farming.swinging) and Time.get_ticks_msec() < deadline: await process_frame
	var backs := [0]
	scene.back_requested.connect(func(): backs[0] += 1)
	Keys.tap(root, KEY_ESCAPE)
	await process_frame
	_check(backs[0] == 1, "keys: Esc with nothing open leaves the farm")
	RouterFixture.restore(root, router, real_router)
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(own_dir): DirAccess.remove_absolute(own_dir.path_join(name))
	DirAccess.remove_absolute(own_dir)

## SEN-C-849: only the regrowth models with their own meshes reach this check. Both conifer ages use
## YOUNG_PINE, broadleaf saplings, broadleaf young trees and the fallen branch use SAPLING.
func _flat_paint(batch: MultiMeshInstance3D, model: String) -> bool:
	if batch == null or batch.multimesh == null or batch.multimesh.mesh == null: return false
	var paint := batch.material_override as ShaderMaterial
	if paint == null or paint.shader == null or paint.shader.resource_path != "res://modules/dynamic_farm/parcel_paint.gdshader":
		return false
	var pine := model in ["FirSapling", "FirYoung", "SpruceSapling", "SpruceYoung"]
	var expected := Kit.Finish.YOUNG_PINE if pine else Kit.Finish.SAPLING
	var height = paint.get_shader_parameter("height_m")
	return paint.get_shader_parameter("surface_kind") == expected and height is float \
		and is_equal_approx(height, maxf(batch.multimesh.mesh.get_aabb().end.y, 0.001))

## C-345: saplings, young trees and fallen branches use SEN-C-308's vertex-coloured models, grown trees
## use the groves' four. A cell keeps its species from sapling to grown tree.
func _regrowth_art(farming: Node, wild: Dictionary) -> void:
	var art: Dictionary = WildArt.art()
	var own := {"sapling": "Sapling", "tree_small": "Young", "twig": "FallenBranch"}
	var drawn := 0
	for cell: Vector2i in farming._wild_items:
		var item: Dictionary = farming._wild_items[cell]
		if not own.has(item.kind):
			_check(not item.has("mesh") and item.asset in art[item.kind].ids, "regrowth art: %s keeps %s" % [item.kind, item.asset])
			continue
		var pair: Array = farming._wild_drawn.get(cell, [])
		var batch: MultiMeshInstance3D = pair[0] if pair.size() == 2 else null
		var mesh: Mesh = batch.multimesh.mesh if batch != null and batch.multimesh != null else null
		var colours = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] if mesh != null and mesh.get_surface_count() == 1 else null
		_check(str(item.asset).ends_with(own[item.kind]) and mesh == WildArt.model_record(item.asset).get("mesh")
			and colours is PackedColorArray and not colours.is_empty(),
			"regrowth art: %s at %s is %s in vertex colours" % [item.kind, cell, item.asset])
		_check(_flat_paint(batch, item.asset), "regrowth art: %s at %s has its species finish and mesh height" % [item.asset, cell])
		drawn += 1
	_check(drawn > 0, "regrowth art: some saplings, young trees or branches came up (%d)" % drawn)
	# Every species from sapling to grown tree, on the same cells: one species per cell; a young tree blocks, a sapling not.
	var cells := []
	for key: String in wild: cells.append(key)
	var species_ok := true
	var stages := {}
	for kind: String in ["sapling", "tree_small", "tree_big"]:
		var one := {}
		for key: String in cells: one[key] = {"k": kind, "at": 0}
		for item: Dictionary in WildArt.layout(one, scene._walk, farming.rules.regrow):
			stages[item.cell] = stages.get(item.cell, []) + [art[kind].ids.find(item.asset)]
			if kind == "tree_small": species_ok = species_ok and bool(item.collision_proxy.solid)
			if kind == "sapling": species_ok = species_ok and not bool(item.collision_proxy.solid)
	var seen := {}
	for cell: Vector2i in stages:
		var picks: Array = stages[cell]
		species_ok = species_ok and picks.size() == 3 and picks[0] >= 0 and picks[0] == picks[1] and picks[1] == picks[2]
		if not picks.is_empty(): seen[picks[0]] = true
	_check(species_ok and seen.size() == 4, "regrowth art: a cell's tree is one species at every stage, all four come up (%d)" % seen.size())

## SEN-C-814: the farm's music (Music, test_music) comes in once the own farm is up, keeps playing with the cottage pushed
## over it (suspend), fades out when the farm leaves, and comes back up when a farm opens again while it is still fading.
func _music() -> void:
	Music.reset()
	await _open()
	await process_frame
	_check(Music.playing() == Music.FARM and Music.track() == &"bgm_farm_01" and Music.player().voice().playing,
		"music: the own farm up, bgm_farm_01 plays on the Music bus")
	scene.suspend()
	await process_frame
	_check(Music.playing() == Music.FARM, "music: the cottage over the farm (suspended), it goes on")
	scene.resume()
	scene.queue_free()
	await process_frame
	await process_frame
	var m := Music.player()
	_check(Music.playing() == &"" and m.stopping and m.voice().playing, "music: the farm left, fading out")
	await _open()
	await process_frame
	_check(Music.playing() == Music.FARM and m.voice().playing, "music: a farm opened again while it faded: back up")
	scene.queue_free()
	await process_frame
	Music.reset()

func _store() -> RefCounted:
	var store := LocalStore.new(raw.block_id, dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	return store

## `farm` defaults to the fixture; `net_store` leaves the save to the scene's own server store, as the map opens it.
func _open(store: RefCounted = null, farm: Dictionary = {}, net_store := false) -> Node:
	var opened := raw if farm.is_empty() else farm
	var args := {"farm": opened, "dataset": opened.dataset_version, "block_id": opened.block_id, "own_parcel": true}
	if not net_store: args.farm_store = store if store != null else _store()
	scene = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup(args)
	if store is FlakyStore: store.scene = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	scene.preview_error.connect(func(message): push_error(message))
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 30000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	_check(state.ready, "own parcel opens")
	await process_frame
	return scene.get_node("ParcelFarming")

## Presses the key on `cell` and waits for the press to finish (walk, labour clip, result).
## Returns what was seen: {clips, moved, early}: the rig's animations while busy, the distance
## from the start, and whether the farm changed while the labour clip was still playing. C-606: also {speed, spin}: the
## fastest the drawn right hand moved (m/s, in the rig's space) and the most the figure turned in a frame beyond its
## turn speed (degrees; 0 when it never turned faster).
func _press(farming: Node, cell: Vector2i) -> Dictionary:
	farming.pick(cell)
	await process_frame
	await process_frame
	var seen := {"clips": {}, "moved": 0.0, "early": false, "pail": false, "floats": [], "verbs": {}, "trace": [], "till_while_fading": false,
		"speed": 0.0, "spin": 0.0, "tools": {}}
	var start: Vector3 = scene._walk.position
	var version: int = farming.farm_version
	var player := scene._rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	var hand := _hand_mark()
	var last_hand: Vector3 = scene._rig.to_local(hand.global_position)
	var last_yaw: float = scene._rig.global_rotation.y
	farming._key.pressed_down.emit()
	var deadline := Time.get_ticks_msec() + 30000
	# C-236: a yard obstacle takes its hits with the key held (busy only while walking and while the clear is out).
	while (farming.busy or farming.swinging) and Time.get_ticks_msec() < deadline:
		if player != null: seen.clips[player.current_animation] = true
		var pail = scene._rig.get_node_or_null("BucketGesture")
		if pail != null and pail.visible and scene._labour_left > 0.0: seen.pail = true
		for tool in _held_tools(): seen.tools[tool] = true   # C-608
		if scene._labour_left > 0.0 and farming.farm_version != version: seen.early = true
		for text in _floats(farming): if not text in seen.floats: seen.floats.append(text)
		if farming.swinging: seen.verbs[farming._key.verb] = true
		seen.trace.append(_key_look(farming))
		var dt: float = scene.get_process_delta_time()   # the frame's: what the scene turns and the clips play by
		await process_frame
		var at: Vector3 = scene._rig.to_local(hand.global_position)
		var yaw: float = scene._rig.global_rotation.y
		if dt > 0.0:
			seen.speed = maxf(seen.speed, at.distance_to(last_hand) / dt)
			# How much more the figure turned than the scene's turn speed allows in that frame (dt as it clamps it).
			seen.spin = maxf(seen.spin, rad_to_deg(absf(angle_difference(last_yaw, yaw)) - scene.TURN_SPEED * minf(dt, 0.1)))
		last_hand = at
		last_yaw = yaw
	_check(not farming.busy and not farming.swinging, "a press finishes")
	farming._key.released.emit()
	await process_frame
	# C-246: the key goes on being watched while the stage still plays the object out (a yard tree fading away).
	var idle := Time.get_ticks_msec() + 3000
	while farming.gather_stage != null and (farming.gather_stage.active() or _fading(farming)) and Time.get_ticks_msec() < idle:
		seen.trace.append(_key_look(farming))
		if farming._key.verb == "Till" and _fading(farming): seen.till_while_fading = true
		await process_frame
	for _i in 3:
		seen.trace.append(_key_look(farming))
		await process_frame
	seen.moved = start.distance_to(scene._walk.position)
	return seen

## C-691: the sounds played (Sfx) since the last call, forgotten then.
func _heard() -> Array:
	var out := []
	out.append_array(Sfx.played)
	Sfx.reset()
	return out

## C-608: the grip's tools in the right hand this frame (GatherGrip's Axe / Pickaxe / Spade shown), [] for none.
func _held_tools() -> Array:
	var grip: Node = scene._rig.get_node_or_null("GatherGrip")
	if grip == null: return []
	return ["Axe", "Pickaxe", "Spade"].filter(func(name): return (grip.get_node("Hand/Grip/" + name) as Node3D).visible)

## C-608: once the labour clip is over (the player free again), whether every grip tool is put away.
func _tools_away() -> bool:
	var deadline := Time.get_ticks_msec() + 5000
	while scene.labour_left() > 0.0 and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	return scene.labour_left() == 0.0 and _held_tools().is_empty()

## C-606: the rig's right wrist as drawn (after the skeleton's modifiers, which its own bone poses leave out).
func _hand_mark() -> Node3D:
	var mark := scene._rig.get_node_or_null("HandMark") as Node3D
	if mark != null: return mark
	var attach := BoneAttachment3D.new()
	attach.name = "HandMark"
	attach.bone_name = "Wrist_R"
	attach.use_external_skeleton = true
	attach.external_skeleton = NodePath("../Skeleton3D")
	scene._rig.add_child(attach)
	return attach

## C-606: headless the rig is never on screen and RigActivity stops its clips (SLEEP); kept playing, as on screen.
func _wake_rig() -> void:
	for child in scene._rig.get_children():
		if child.has_method("apply_level"):
			child.set_process(false)
			child.apply_level(0)

## C-246: what the key shows this frame: [verb, state, badge path] (the badge's file, "" for none).
func _key_look(farming: Node) -> Array:
	var badge: Texture2D = farming._keys.tool_icon
	return [farming._key.verb, farming._key.state, badge.resource_path.get_file() if badge != null else ""]

## A target the stage let go of is still fading out (GatherStage.vanish keeps it a child until its tween ends).
func _fading(farming: Node) -> bool:
	for child in farming.gather_stage.get_children():
		if child is Node3D and child.name.begins_with("GatherTarget"): return true
	return false

## Consecutive equal entries of `trace` folded: [[entry, frames], ...].
func _runs(trace: Array) -> Array:
	var out := []
	for look in trace:
		if not out.is_empty() and out.back()[0] == look: out.back()[1] += 1
		else: out.append([look, 1])
	return out

## C-246 (V-770 ①): a yard weed's pull waiting out the 0.9 s after another hit: the stick meanwhile ends the press
## with the weed standing as it was (not gripped and stretched up), nothing in the hand, nothing sent.
func _weed_waits(farming: Node) -> void:
	var weed := {}
	for item: Dictionary in farming._core_plan.layout:
		if str(load("res://modules/dynamic_farm/gather_fx.gd").core(str(item.get("role", ""))).get("kind", "")) == "weed" \
				and not farming._removed.has(item.cell):
			weed = item
			break
	_check(not weed.is_empty(), "the yard has a weed")
	if weed.is_empty(): return
	var cells: Array = weed.get("cells", [weed.cell])
	_check(await scene.approach(cells) == "ok", "the player stands beside the weed")
	farming.pick(weed.cell)
	await process_frame
	await process_frame
	_check(farming._key.verb == "Pull", "the weed's key reads Pull (%s)" % farming._key.verb)
	var version: int = farming.farm_version
	var played: int = farming.gather_stage.played.size()
	# A hit lands just as the press comes (a little ahead, so the wait outlasts the step up to the weed).
	farming._last_contact_ms = Time.get_ticks_msec() + 600
	farming._key.pressed_down.emit()
	farming._key.released.emit()
	var deadline := Time.get_ticks_msec() + 3000
	while not (farming.swinging and scene._route.is_empty() and farming.gather_stage.active()) and Time.get_ticks_msec() < deadline:
		await process_frame
	await process_frame
	var waiting: bool = farming.swinging and not "pull weed" in farming.gather_stage.played.slice(played)
	scene._movement = Vector2(1, 0)
	deadline = Time.get_ticks_msec() + 3000
	while farming.swinging and Time.get_ticks_msec() < deadline: await process_frame
	scene._movement = Vector2.ZERO
	await process_frame
	var target: Node3D = farming.gather_stage._target
	var plant := target.get_node_or_null("Plant") as Node3D if target != null else null
	var anim := target.get_node_or_null("AnimationPlayer") as AnimationPlayer if target != null else null
	_check(waiting and not farming.swinging and not "pull weed" in farming.gather_stage.played.slice(played),
		"the stick during the wait ends the pull before the weed is gripped (%s)" % [farming.gather_stage.played.slice(played)])
	_check(plant != null and plant.visible and plant.scale.is_equal_approx(Vector3.ONE) and (anim == null or anim.current_animation != "pull"),
		"the weed stands as it was (%s)" % [plant.scale if plant else null])
	_check(farming.farm_version == version and farming.obstacle_cells().has(weed.cell), "nothing sent, the weed still there")
	farming.gather_stage.release()

## C-141: steers the stick toward `goal` (or away from it with `away`) until the player is within `near` of it (beyond
## it when away) or `frames` pass; the stick is released after.
func _steer(goal: Vector3, near: float, away := false, frames := 120) -> void:
	for _i in frames:
		var to: Vector3 = goal - scene.player_position()
		to.y = 0
		if (to.length() > near) if away else (to.length() < near): break
		var right: Vector3 = scene._camera.global_basis.x
		right.y = 0
		var forward: Vector3 = -scene._camera.global_basis.z
		forward.y = 0
		var d := -to.normalized() if away else to.normalized()
		scene._movement = Vector2(d.dot(right.normalized()), -d.dot(forward.normalized())).normalized()
		await process_frame
	scene._movement = Vector2.ZERO
	await process_frame

## The player stands beside `cells` (not on them) and faces them.
func _beside(cells: Array) -> bool:
	var here: Vector2i = scene._walk.cell_at(scene._walk.position)
	if here in cells: return false
	var centre := Vector3.ZERO
	for cell: Vector2i in cells: centre += scene._walk.point(cell)
	var to: Vector3 = centre / cells.size() - scene._walk.position
	to.y = 0
	var near := false
	for cell: Vector2i in cells:
		var d: Vector2i = cell - here
		near = near or (absi(d.x) <= 1 and absi(d.y) <= 1)
	return near and scene._facing.dot(to.normalized()) > 0.9

func _key(farming: Node, cell: Vector2i) -> Array:
	farming.pick(cell)
	await process_frame
	await process_frame
	return [farming._key.verb, farming._key.cost, farming._key.state]

func _obstacle_instances(farming: Node) -> int:
	var count := 0
	for batch in farming._core_root.get_children():
		if batch is MultiMeshInstance3D: count += batch.multimesh.instance_count
	return count

func _first_visit() -> void:
	# Stand-in for C-33: a cottage already placed in a save from before C-150 (only `house`, no `buildings`).
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var seeded := ParcelFarm.empty_state()
	seeded.erase("buildings")
	seeded.house = {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	DirAccess.make_dir_recursive_absolute(dir)
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 0, "farm": seeded}))
	file.close()
	var flaky := FlakyStore.new(_store(), 2)
	var farming := await _open(flaky)
	_check(flaky.calls == 2 and flaky.first_call_ready, "entry starts once the scene is up and retries a lost request once")
	_check(flaky.covered_at_call, "the parcel is covered until the save is applied")
	_check(farming.farm.is_empty() and farming._keys.visible and farming._key.verb == "Retry", "a failed entry offers Retry")
	_check(not farming._bar.visible, "no quick bar before the save is applied")
	_check(farming._cover.visible and farming._cover_label.text == farming.get_script().OPEN_FAILED, "a failed entry stays covered and says so")
	var spawn_at: Vector3 = scene._walk.position
	scene._movement = Vector2(1, 0)
	for _i in 5: await process_frame
	scene._movement = Vector2.ZERO
	_check(scene._walk.position == spawn_at, "no walking before the save is applied")
	farming._key.pressed_down.emit()
	await process_frame
	await process_frame
	_check(not farming._cover.visible, "the cover lifts once the save is applied")
	_check(farming.farm.bag.get("hoe_starter") == 1 and farming.farm.bag.get("seed_carrot") == 3, "first entry: 1 hoe, 3 carrot seeds")
	# C-151: the one-off grant (the pail) comes with the first-entry gift; SEN-C-776 (R25): the gift's Timber and Stone for a
	# well and a coop (their blueprints, as the cottage's, are kept from the start, not items).
	_check(farming.last_gains == {"hoe_starter": 1, "seed_carrot": 3, "wood": 10, "stone": 8, "pail": 1},
		"the gift is announced item by item, its Timber, Stone and the pail too: %s" % [farming.last_gains])
	# Floats stack at most four lines; a fifth kind joins the newest line (C-185 MS-06); every item still flies (at most five).
	_check(_floats(farming) == ["+1 Starter Spade", "+3 Carrot Seeds", "+10 Timber", "+8 Stone · +1 Pail"],
		"one float per gift item, the fifth merged into the fourth: %s" % [_floats(farming)])
	_check(_flights(farming) == 5, "each gift item flies to the quick bar")
	await create_timer(1.2).timeout
	_check(_heard().has(Sfx.PICKUP), "C-691 (SEN-C-690 R1): the gift's icons chime as they land on the bar")
	_check(not farming._toast.current_text().begins_with("Received"), "no gift toast")
	_check(not scene._hint.visible, "no preview hint on one's own farm")
	# SEN-C-776 (R25): the well comes right after the house (it waters), from the gift's Timber and Stone.
	_check(_tip(farming) == "Open your Bag to place your well.", "the guide's card teaches the well once the house stands: " + _tip(farming))
	await process_frame
	var tip_rect: Rect2 = farming._tip.get_global_rect()
	_check(tip_rect.position.y >= scene._place_chip.get_global_rect().end.y and tip_rect.end.y < farming._bar.get_global_rect().position.y,
		"the card sits under the top bar's two rows, above the quick bar: %s / %s / %s" % [tip_rect, scene._place_chip.get_global_rect(), farming._bar.get_global_rect()])
	await _room_toasts_under_guide(farming)
	await _guide_under_team_row(farming)
	await _profile_from_avatar(farming)
	farming._tip.tapped.emit()
	_check(_tip(farming) == "", "a tap closes the card")
	# C-186 (C-185 §3.1 D): the seeds sit on the Seeds end, the four middle slots hold the rest in bag order.
	# C-228 (SEN-C-227 D4): the blueprints stay in the bag and the blueprint book, off the quick bar.
	_check(farming._bar.visible and _bar_counts(farming) == {"hoe_starter": 1, "pail": 1},
		"quick bar shows hoe and pail, no blueprints")
	_check(farming._bar.slots.map(func(slot): return slot.id) == ["hoe_starter", "pail"],
		"the tools first, the pail beside the hoe (C-151)")
	_check(farming._bar.seeds_item.get("id") == "seed_carrot" and farming._bar.seeds_end().visible, "the Seeds end shows the carrot seeds")
	_check(farming._bar.slots[0].icon == UiArt.item("spade") and farming._bar.slots[0].icon != null
		and farming._bar.seeds_item.icon == UiArt.item("seed_carrot"),
		"the till tool shows the spade (C-649), the seeds C-86's v3 item art (C-105)")
	# C-649: the till tool is named and drawn as the spade the player digs with (C-635, owner SEN-Q-990); the save's id stays.
	_check(farming.item_name("hoe_starter") == "Starter Spade" and farming._bar.slots[0].icon != UiArt.item("row_tool"),
		"the till tool reads Starter Spade, no longer the hoe's name or art")
	_check(farming._bar.slots[1].icon == load("res://modules/dynamic_farm/parcel_items.gd").icon_of("pail") and farming._bar.slots[1].icon != null,
		"the pail has its icon (C-151)")
	_check(farming._bar.bag_icon == UiArt.bag_end() and farming._bar.bag_icon != UiArt.SYS_BAG and scene._coins_icon.texture == UiArt.COIN,
		"the Bag end shows the v3 bag coloured (C-211), the coins capsule the v3 coin (C-105)")
	# C-338: the controls' build timed part by part (FARM_UI_BUILD), for a device's cold entry.
	_check(farming.ui_parts.map(func(part): return part[0]) == ["start", "cover", "bar", "bar_in", "key", "buttons", "toast", "tip"],
		"the controls' build is timed part by part (C-338): %s" % [farming.ui_parts.map(func(part): return part[0])])
	_check(scene._coins_capsule.visible and scene._coins.text == "0", "the top bar shows the parcel's coins, 0 on a new parcel (C-59)")
	scene._on_farm_changed(farming.farm.merged({"coins": 12}, true))
	_check(UiMotion.rolling(scene._coins), "the coins roll to the new number (C-186 MS-03)")
	await create_timer(0.5).timeout
	_check(scene._coins.text == "12", "the coins follow the save")
	scene._on_farm_changed(farming.farm)
	await _held(farming)
	var uses: String = farming.key_item()
	_check(farming._keys.tool_icon == (farming.item_icon(uses) if uses != "" else null) and not farming._keys.switch_visible
		and farming._bar.in_use == uses, "C-302: the key's badge and the bar's gold frame name what the press uses (%s), no switch" % uses)
	await _bag_drawer(farming)
	var walk = scene._walk
	# Clear a tree (a 2×2 block) on a cell other than its anchor: C-236 (SEN-Q-345 Q4) it is chopped, three chops with the
	# key held, and only the last one sends the one `clear_obstacle`; C-290: it names the tree's role, 3 Energy for 2 Timber.
	# SEN-C-793: one in the land, so the ground under it tills once it is gone.
	var tree := {}
	for item: Dictionary in farming._core_plan.layout:
		if item.solid and item.get("cells", []).size() > 1 and (item.cells as Array).all(func(c): return Space.in_land(farming._data, c)):
			tree = item
			break
	_check(not tree.is_empty(), "the fixture has a tree")
	var obstacle: Vector2i = tree.get("cell", Vector2i(-1, -1))
	var block: Array = tree.get("cells", [])
	_check(not walk.clear_position(walk.point(obstacle)), "the obstacle blocks the walk")
	var before := _obstacle_instances(farming)
	var key: Array
	var all_clear := block.size() == 4
	for at: Vector2i in block:
		all_clear = all_clear and farming.obstacle_cells().has(at) and await _key(farming, at) == ["Chop", "3 Energy", UiSceneAction.State.DEFAULT]
	_check(all_clear, "every cell under the tree offers Chop (its Clear), none Till")
	_check(farming._keys.tool_icon == preload("res://assets/ui/icons/lucide/axe.svg"), "the axe on the badge")
	_check(not _beside(block), "the tree starts out of reach")
	# The stick cancels the walk: nothing is sent.
	farming.pick(block.back())
	await process_frame
	var version: int = farming.farm_version
	farming._key.pressed_down.emit()
	for _i in 3: await process_frame
	var walking: bool = not scene._route.is_empty() and farming.busy and farming.target == block.back()
	scene._movement = Vector2(0, 1)
	await process_frame
	scene._movement = Vector2.ZERO
	await process_frame
	_check(walking and scene._route.is_empty() and not farming.busy and farming.farm_version == version and farming.farm.cleared.is_empty(), "the stick cancels a walk, nothing sent")
	_heard()
	var seen := await _press(farming, block.back())
	_check(seen.moved > data.cell_m and _beside(block), "the player walks beside the tree and faces it")
	await create_timer(1.2).timeout
	_check(not _heard().has(Sfx.PICKUP), "C-691: a gathering's flight is silent on landing, the gather stage chimed its own pickup")
	# The last chop sends at its contact, before its follow-through ends (SEN-C-234 §3), so the farm changes mid-clip.
	_check(seen.clips.has("gather/labour_chop"), "the chop clip plays, the tree goes with the last chop (%s)" % [seen])
	_check(seen.tools.keys() == ["Axe"], "C-608: chopping holds the axe, never the hoe (%s)" % [seen.tools])
	_check(seen.verbs.keys() == ["Chop"], "V-774: the key reads Chop until the tree is gone, never Till under the falling tree (%s)" % [seen.verbs])
	# C-246 (C-236#71): the tool badge, the verb and the key's state change together. Past the walk (busy: Pending), the
	# key reads Chop with the axe for the hits, the fall and the fade, then Till with the hoe, in one frame, once the
	# tree is gone: never the hoe beside Chop, never Chop again after Till.
	var axe := "axe.svg"
	var hoe: String = farming.item_icon("hoe_starter").resource_path.get_file()
	var walked: Array = _runs(seen.trace.filter(func(look): return look[1] != UiSceneAction.State.PENDING)).map(func(run): return run[0])
	_check(walked == [["Chop", UiSceneAction.State.DEFAULT, axe], ["Till", UiSceneAction.State.DEFAULT, hoe]]
		and seen.trace.all(func(look): return look[2] == (axe if look[0] == "Chop" else hoe)),
		"the key's badge, verb and state switch together, Chop and the axe until the tree is gone (%s)" % [_runs(seen.trace)])
	_check(not seen.till_while_fading, "Till only once the tree has faded out")
	_check(farming.gather_stage.played.count("hit tree 1/3 stage 0") == 1 and farming.gather_stage.played.has("hit tree 2/3 stage 1")
		and farming.gather_stage.played.has("finish tree"), "three chops, the third fells it (%s)" % [farming.gather_stage.played])
	_check(farming.farm.cleared == [ParcelFarm.key(obstacle)] and _obstacle_instances(farming) == before - 1, "the held press clears it, named by its anchor")
	var freed := true
	for at: Vector2i in block:
		freed = freed and not farming.obstacle_cells().has(at) and not (await _key(farming, at))[0] in ["Clear", "Chop"]
	_check(freed and walk.clear_position(walk.point(obstacle)), "and frees the whole block and the walk")
	_check(farming.farm.bag.get("hoe_starter") == 1 and farming.energy_value() == 197, "clearing uses no item, the tree's 3 Energy (C-290)")
	_check(farming.farm.bag.get("wood") == 12 and farming.farm.get("cleared_drops") == {"tree": 1} and farming.last_gains == {"wood": 2},
		"C-290: the tree gives 2 Timber into the bag, beside the gift's 10 (%s)" % [farming.farm.bag])
	_check("−3 Energy" in seen.floats and "+2 Timber" in seen.floats, "the Energy it cost and the Timber float up: %s" % [seen.floats])
	_check(farming.gather_stage.played.has("drop wood"), "C-290: the Timber pops from the felled tree (%s)" % [farming.gather_stage.played])
	await _weed_waits(farming)
	# Till, sow, wait, harvest.
	var cell := _free_cell(data, farming)
	_check(await _key(farming, cell) == ["Till", "2 Energy", UiSceneAction.State.DEFAULT], "a free core cell offers Till for 2 Energy")
	_heard()
	seen = await _press(farming, cell)
	_check(_beside([cell]) and seen.clips.has("spade/till") and not seen.early, "till: beside the cell, facing it, the till clip")
	var heard := _heard()
	_check(heard.has(Sfx.DIG) and not heard.has(Sfx.TAP), "C-691 (SEN-C-690 F1): tilling makes the spade's sound, the key no tap (%s)" % [heard])
	_check(seen.tools.keys() == ["Spade"], "C-608: tilling holds the spade, no other tool (%s)" % [seen.tools])
	_check(await _tools_away(), "C-608: the till clip done, the spade is put away (%s)" % [_held_tools()])
	_check(ParcelFarm.key(cell) in farming.farm.tilled and farming._crop_art.counts().soil == {"dry": 1, "wet": 0}, "one press tills, one dry soil block drawn")
	# SEN-C-776: still the well's step (closed by the tap above): no card until the step changes.
	_check(_tip(farming) == "" and farming.tip_step == "well", "tilled before the well: the well's step stays, its card closed: " + _tip(farming))
	await _sow_line_follows_seed(farming)
	_check(await _key(farming, cell) == ["Sow", "3 Energy", UiSceneAction.State.DEFAULT], "tilled soil offers Sow for 3 Energy")
	# C-302 (takes over C-343's points): on the guide's Sow step the key sows, the Flatten capsule beside it.
	_check(farming.tip_step == "well" and _second_verb(farming) == "Flatten", "C-302: tilled soil: Sow, Flatten beside it (%s / %s)"
		% [farming.tip_step, _second_verb(farming)])
	seen = await _press(farming, cell)
	_check(seen.moved < 0.01 and seen.clips.has("labour_sow"), "already beside it: no walk, the sow clip")
	_check(_heard() == [Sfx.SOW], "C-691 (SEN-C-690 F2): sowing makes the seed's sound")
	_check(seen.tools.is_empty(), "C-608: sowing holds no tool (%s)" % [seen.tools])
	var crop: Dictionary = farming.farm.crops.get(ParcelFarm.key(cell), {})
	_check(ParcelFarm.is_dry(crop) and crop.get("ripe_at") == ParcelFarm.NEVER and farming.farm.bag.seed_carrot == 2, "sown: dry, not counting time (C-151), one seed used")
	await create_timer(0.5).timeout   # C-186 MS-03: the chip's number rolls
	_check(farming.energy_value() == 192 and scene._header.get_node("Energy").value_label.text == "192/200", "clear a tree 3 (C-290) + till 2 + sow 3: the top bar's chip reads 192/200")
	# C-186 (C-185 §3.1 D): the seeds sit on the Seeds end (icon and word, no count); the middle slots do not hold them.
	_check(farming._bar.seeds_item.get("id") == "seed_carrot" and not _bar_counts(farming).has("seed_carrot"), "the Seeds end keeps the seeds")
	_check(_seeds_end(farming) == ["Carrot", "×2", 1.0], "C-287 (G10): sown, the Seeds end counts one seed fewer (%s)" % [_seeds_end(farming)])
	_check(farming._crop_art.counts().stages == [0, 1, 0, 0, 0, 0, 0], "C-138: the sown carrot shows its sowing stage at once")
	_check(not farming.wet_soil_preview and farming._crop_art.counts().soil == {"dry": 1, "wet": 0}, "C-138: no watering yet, the soil is dry")
	farming.wet_soil_preview = true
	farming._draw_crops()
	_check(farming._crop_art.counts().soil == {"dry": 0, "wet": 1}, "C-138: the development switch previews wet soil")
	farming.wet_soil_preview = false
	farming._draw_crops()
	# C-151: the dry carrot waits for water: the guide asks for the well, the key for water the pail does not hold yet.
	_check(_tip(farming) == "Open your Bag to place your well.", "a dry carrot and no well: the card asks for the well: " + _tip(farming))
	_check(await _key(farming, cell) == ["Water", "Pail empty", UiSceneAction.State.UNAVAILABLE], "a dry carrot: Water, the pail empty")
	version = farming.farm_version
	_heard()
	await _press(farming, cell)
	_check(farming._toast.current_text() == "Pail empty" and farming.farm_version == version, "pressed with an empty pail: says so, sends nothing")
	_check(_heard() == [Sfx.ERROR], "C-691 (SEN-C-690 U3): a refused press is heard as the error sound alone")
	_check(await _place_from_book("well"), "the book's Well card opens the placement for the well")
	_heard()
	scene._placement._bar.confirmed.emit()
	for _i in 3: await process_frame
	_check(_heard().has(Sfx.CONFIRM), "C-691 (SEN-C-690 U2): the well's placement answered makes the confirm sound")
	var well_cell := Building.at_of(ParcelFarm.wells(farming.rules, farming.farm)[0])
	_check(_tip(farming) == "Fill your pail at the well, then press Water on your seeds.", "with the well up the card asks for water: " + _tip(farming))
	_check(await _key(farming, well_cell) == ["Fill", "2 Energy", UiSceneAction.State.DEFAULT], "at the well: Fill for 2 Energy")
	seen = await _press(farming, well_cell)
	_check(_beside([well_cell]) and farming.farm.pail_water == 3 and farming.energy_value() == 190, "fill: beside the well, the pail full, 2 Energy")
	_check(_heard().has(Sfx.WELL), "C-691 (SEN-C-690 F4): the pail filled at the well makes its sound")
	_check(seen.pail and seen.tools.is_empty(), "C-608: filling holds the pail, no hoe (%s)" % [seen.tools])
	# C-302 (C-343's points): on the guide's Water step the key waters, the Flatten capsule beside it.
	key = await _key(farming, cell)
	_check(key[0] == "Water" and key[2] == UiSceneAction.State.DEFAULT and farming.tip_step == "water_pail" and _second_verb(farming) == "Flatten",
		"C-302: the guide's Water step: Water, Flatten beside it (%s / %s / %s)" % [key, farming.tip_step, _second_verb(farming)])
	_heard()
	seen = await _press(farming, cell)
	_check(_heard().has(Sfx.WATER), "C-691 (SEN-C-690 F3): watering makes the three drops")
	_check(_beside([cell]) and seen.clips.has("pail/pour") and not ParcelFarm.is_dry(farming.farm.crops[ParcelFarm.key(cell)])
		and farming.farm.pail_water == 2, "water: beside the cell, the pail's pour (C-153), one of the pail's 3 used")
	_check(seen.pail and seen.tools.is_empty(), "C-608: watering holds the pail, no hoe (%s)" % [seen.tools])
	_check(farming._crop_art.counts().soil == {"dry": 0, "wet": 1}, "C-151: the watered cell's soil turns wet")
	key = await _key(farming, cell)
	_check(key[0] == "Growing" and key[1] in ["Ready in 1:00", "Ready in 0:59", "Ready in 0:58"] and key[2] == UiSceneAction.State.UNAVAILABLE, "growing counts down from the watering")
	await _press(farming, cell)
	_check(farming._toast.current_text() == "Not ripe yet" and not farming.farm.bag.has("crop_carrot"), "no harvest before 60 s")
	await _gather_taught(farming)
	# The refusals: outside the core, on the protected path, under the house.
	_check(await _key(farming, _outside_cell(data)) == ["Till", "Not farmland", UiSceneAction.State.UNAVAILABLE], "outside the core refuses")
	_check(await _key(farming, data.spawn) == ["Till", "On the path", UiSceneAction.State.UNAVAILABLE], "the protected path refuses")
	var under_house := house_at
	for at: Vector2i in ParcelFarm.building_footprint(ParcelFarm.home_building(farming.farm)):
		if not farming._obstacles.has(at) and not Space.door_row(farming.farm).has(at): under_house = at
	_check(await _key(farming, under_house) == ["Till", "House here", UiSceneAction.State.UNAVAILABLE], "the house refuses")
	version = farming.farm_version
	await _press(farming, data.spawn)
	_check(farming.farm_version == version and farming._toast.current_text() == "On the path", "a refused press sends nothing")
	# A free cell with nowhere to stand: fence its eight neighbours off the walk.
	var fenced := _free_cell(data, farming, [cell])
	var fence: Array = []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0: continue
			var post := Proxy.new({"shape": "cylinder", "radius_m": 0.4, "height_m": 1.0, "center_xz_m": [0, 0], "solid": true},
				Transform3D(Basis(), walk.point(fenced + Vector2i(dx, dy))), 1.0)
			walk.add_prop(post)
			fence.append(post)
	var at_start: Vector3 = walk.position
	seen = await _press(farming, fenced)
	_check(farming._toast.current_text() == farming.get_script().UNREACHABLE and farming.farm_version == version and seen.moved < 0.01, "nowhere to stand: says so, sends nothing")
	for post in fence: walk.remove_prop(post)
	_check(walk.position == at_start, "and the player stays put")
	shift[0] += 60000
	farming._clock_offset_ms += 60000
	_check(await _key(farming, cell) == ["Harvest", "", UiSceneAction.State.DEFAULT], "ripe after 60 s; harvesting is free, no price (LOCK-02)")
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(_tip(farming) == "Your carrot is ripe. Press Harvest!", "a ripe carrot brings the harvest card: " + _tip(farming))
	_check(farming._crop_art.counts().stages == [0, 0, 0, 0, 0, 0, 1], "C-138: the ripe carrot is drawn mature")
	var syncs: int = farming._crop_art.syncs
	await create_timer(farming.get_script().REDRAW_S * 3).timeout
	_check(farming._crop_art.syncs == syncs and farming._crop_art.next_change_ms == ParcelFarm.NEVER,
		"C-265: a still field with only a ripe carrot is not redrawn every 0.25 s")
	# C-267: the same save dictionary is not compared again; an equal copy is compared once and not redrawn; a changed
	# one is redrawn.
	_check(is_same(farming._farm_matched, farming.farm) and farming._matches_drawn(), "C-267: the drawn save is remembered by identity")
	var kept: Dictionary = farming.farm
	farming.farm = kept.duplicate(true)
	farming._draw_crops()
	_check(farming._crop_art.syncs == syncs and is_same(farming._farm_matched, farming.farm),
		"C-267: an equal copy of the save is compared once, then remembered, and not redrawn")
	var changed: Dictionary = kept.duplicate(true)
	changed.crops.erase(changed.crops.keys()[0])
	farming.farm = changed
	farming._draw_crops()
	_check(farming._crop_art.syncs == syncs + 1 and farming._crop_art.counts().stages == [1, 0, 0, 0, 0, 0, 0],
		"C-267: a changed save is still redrawn: %s" % [farming._crop_art.counts()])
	farming.farm = kept
	farming._draw_crops()
	_check(farming._crop_art.syncs == syncs + 2 and farming._crop_art.counts().stages == [0, 0, 0, 0, 0, 0, 1],
		"C-267: and the original save draws its ripe carrot again")
	syncs = farming._crop_art.syncs
	# C-141: walk off, then into the ripe carrot.
	var plant: Vector3 = walk.point(cell)
	_check(farming.sway and farming._crop_art.ripe_layer(farming.get_script().CropArt.MATURE), "C-141: crop sway is on by default, the mature stage sways")
	await _steer(plant, 1.2, true)
	farming.set_sway(true)
	# C-287 (G09): away from the ripe carrot the key does not read Harvest: the card says to walk up to it and the arrow
	# points at it.
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(farming._key.verb != "Harvest" and _tip(farming) == "Your carrot is ripe. Walk up to it to harvest."
		and farming.guide_target.get("cell") == ParcelFarm.key(cell) and farming.pointer.visible,
		"C-287: away from it the card says to walk up to the ripe carrot, the arrow on it (%s / %s / %s)" % [farming._key.verb,
		_tip(farming), farming.guide_target])
	_check(farming._crop_art.shake_of(cell).is_empty(), "C-141: away from the carrot, nothing shakes")
	await _steer(plant, 0.2)
	var shook: Dictionary = farming._crop_art.shake_of(cell)
	_check(farming.sway_triggers == 1 and not shook.is_empty() and is_equal_approx((shook.push as Vector2).length(), 1.0),
		"C-141: walking into the ripe carrot shakes it once at full amplitude: %d %s" % [farming.sway_triggers, shook])
	for _i in 20: await process_frame
	_check(farming.sway_triggers == 1, "C-141: standing in it shakes nothing more")
	await create_timer(1.3).timeout
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(farming._crop_art.shake_of(cell).is_empty(), "C-141: the shake is over 1.2 s on")
	# C-302 (C-343's points; C-340's hoe in hand is gone): on the guide's first Harvest the ripe carrot reads Harvest with
	# the Flatten capsule beside it, also after picking the hoe in the bag; the card says to press it and the arrow goes.
	farming.open_bag("hoe_starter")
	await process_frame
	farming.close_bag()
	for _i in 3: await process_frame
	_check(await _key(farming, cell) == ["Harvest", "", UiSceneAction.State.DEFAULT] and _second_verb(farming) == "Flatten",
		"C-302: the guide's Harvest step: Harvest, Flatten beside it (%s / %s)" % [farming._key.verb, _second_verb(farming)])
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(_tip(farming) == "Your carrot is ripe. Press Harvest!" and not farming.pointer.visible,
		"C-302: the card says to press Harvest, no arrow: " + _tip(farming))
	_heard()
	seen = await _press(farming, cell)
	_check(_beside([cell]) and seen.clips.has("labour_harvest") and not seen.early, "harvest: beside the cell, the harvest clip")
	_check(farming.farm.bag.get("crop_carrot") == 1 and farming.last_gains == {"crop_carrot": 1}, "harvest goes to the bag")
	_check("+1 Carrot" in _floats(farming) and _flights(farming) >= 1, "the harvest floats up and flies into the bag")
	await create_timer(1.2).timeout
	heard = _heard()
	_check(heard.has(Sfx.HARVEST) and heard.has(Sfx.PICKUP) and heard.find(Sfx.HARVEST) < heard.find(Sfx.PICKUP),
		"C-691 (SEN-C-690 F5, R1): the pull, then the carrot's chime as it lands on the bar (%s)" % [heard])
	_check(_bar_counts(farming).get("crop_carrot") == 1, "the quick bar shows the carrot")
	_check(_tip(farming) == "Head back to the map and tap Washington Square to sell your carrot.", "after the first harvest the card sends the carrot to the Market (C-61, C-115: at Washington Square): " + _tip(farming))
	_check(ParcelFarm.key(cell) in farming.farm.tilled and farming._crop_art.counts().stages == [1, 0, 0, 0, 0, 0, 0], "the soil stays tilled, the carrot is gone")
	_check(farming._crop_art.counts().soil == {"dry": 1, "wet": 0}, "C-151: harvested, the soil is dry again")
	# C-302: harvested, the soil sows again, the Flatten capsule beside the key.
	_check((await _key(farming, cell))[0] == "Sow" and _second_verb(farming) == "Flatten", "C-302: the harvested soil: Sow, Flatten beside it")
	await _press(farming, cell)
	await _press(farming, cell)
	_check(farming.farm.crops.has(ParcelFarm.key(cell)) and not ParcelFarm.is_dry(farming.farm.crops[ParcelFarm.key(cell)]),
		"sow and water again for the reopen check")
	scene.queue_free()
	await process_frame

func _reopen() -> void:
	shift[0] += 20000
	# The standalone package keeps Journey's zh_CN locale (P0's language setup never runs); the parcel stays English
	# without touching the global locale, so Journey's own UI over it keeps the player's language (C-77).
	var outside := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	var flaky := FlakyStore.new(_store(), 1)
	var farming := await _open(flaky)
	_check(TranslationServer.get_locale() == "zh_CN", "the parcel leaves the global locale alone while it is on screen")
	var overlay := Label.new()   # a global UI over the parcel, outside its non-translating tree
	overlay.text = "Carrot"
	root.add_child(overlay)
	await process_frame
	_check(overlay.can_auto_translate() and overlay.tr("Carrot") == "胡萝卜", "a global UI over the parcel still shows 中文")
	overlay.queue_free()
	_check(flaky.calls == 2 and not farming.unavailable and farming._key.verb != "Retry", "one lost entry request is retried without Retry")
	_check(flaky.covered_at_call and not farming._cover.visible, "covered while entering, uncovered with the save applied")
	_check(farming.farm.bag.get("seed_carrot") == 1 and farming.farm.bag.get("hoe_starter") == 1, "reopening grants nothing more")
	_check(farming.last_gains.is_empty() and _floats(farming).is_empty(), "no second gift announced")
	# C-290: the 2 Timber from the yard tree cleared earlier are in the bag too; C-287: and what the first visit gathered
	# round the yard: a tree's 2 more Timber, or a rock's Stone, which comes after the four slots (in the bag only).
	var stone := int(farming.farm.bag.get("stone", 0))
	# C-302 (R3): the middle slots hold the tools and the feeds only; the Timber and Stone stay in the bag.
	# SEN-C-776: the gift's 10 Timber and 8 Stone, less the well's 2 and 4.
	_check(_bar_counts(farming) == {"hoe_starter": 1, "pail": 1, "crop_carrot": 1} and int(farming.farm.bag.get("wood", 0)) == (10 if stone == 5 else 12)
		and farming._bar.seeds_item.get("id") == "seed_carrot", "the quick bar matches the save (%s, Stone %d)" % [_bar_counts(farming), stone])
	var names: Array = farming._bar.cells().slice(0, 3).map(func(c): return str(c.get("_name").text).replace("\n", " "))
	_check(names == ["Starter Spade", "Pail", "Carrot"], "quick bar names stay English: %s" % [names])
	scene.suspend()
	_check(TranslationServer.get_locale() == "zh_CN", "suspended, the locale is unchanged")
	scene.resume()
	await process_frame
	_check(TranslationServer.get_locale() == "zh_CN", "resumed, the locale is still unchanged")
	names = farming._bar.cells().slice(0, 3).map(func(c): return str(c.get("_name").text).replace("\n", " "))
	_check(names == ["Starter Spade", "Pail", "Carrot"], "resumed, quick bar names stay English: %s" % [names])
	_check(farming.farm.cleared.size() == 1 and _obstacle_instances(farming) == farming._core_plan.layout.size() - 1, "the cleared obstacle stays gone")
	_check(farming._crop_art.counts().soil == {"dry": 0, "wet": 1}, "tilled soil is still drawn, wet where watered")
	var key: Array
	for crop_key: String in farming.farm.crops:
		key = await _key(farming, ParcelFarm.parse_key(crop_key))
		_check(farming.farm.crops[crop_key].ripe_at - farming.server_now() <= 40000, "the original ripening time is kept")
	_check(key.size() == 3 and key[0] == "Growing", "still growing after reopening")
	await _full_bag(farming)
	await _kitchen_bag(farming)
	scene.queue_free()
	await process_frame
	_check(TranslationServer.get_locale() == "zh_CN", "leaving the parcel leaves the locale unchanged")
	TranslationServer.set_locale(outside)

## C-407 (V-1458 #2): the owner's room on this farm, its socket a recorder: `Leo is visiting` shows under the real guide
## bar (the scene hands guide_card() to the room), Block / Report's toast in the same place takes its place; then the room
## goes again (this farm's later checks have none).
func _room_toasts_under_guide(farming: Node) -> void:
	var o := P0Online.new()
	o.transport = func(_m: Dictionary): pass
	scene._build_visits(null, o)
	var room: Node = scene.visits
	var guide: Control = farming.guide_card()
	if room == null or room.notices == null:
		_check(false, "the owner's room is built on this farm")
		return
	o._message(JSON.stringify({"t": "joined", "rejoined": false, "self": 1, "room": 1, "capacity": 9, "epoch": 1}))
	o._message(JSON.stringify({"t": "roster", "count": 1, "members": [{"id": 1, "player": "me00me00me00me00", "name": "Sen"}]}))
	o._message(JSON.stringify({"t": "peer", "count": 2, "member": {"id": 4, "player": "ab12ab12ab12ab12", "name": "Leo"}}))
	await process_frame
	var notice: ToastLayer = room.notices
	var bar := guide.get_global_rect()
	var pill: Rect2 = notice._panel.get_global_rect()
	_check(guide == farming._tip and guide.is_visible_in_tree() and notice.current_text() == "Leo is visiting"
		and pill.position.y >= bar.end.y and not pill.intersects(bar),
		"the visit notice under the real guide bar, clear of it: %s / %s" % [pill, bar])
	var safety_toast: ToastLayer = room.safety_toast()
	safety_toast.show_toast(load("res://scenes/dynamic_farm/room_safety.gd").REPORT_SENT, ToastLayer.Severity.SUCCESS)
	await process_frame
	var card: Rect2 = safety_toast._panel.get_global_rect()
	_check(notice.current_text() == "" and safety_toast.is_pill() and is_equal_approx(card.position.y, pill.position.y)
		and not card.intersects(bar), "`Report sent` takes the notice's place, under the guide bar too: %s" % card)
	safety_toast.dismiss()
	room.stop()
	for n in [room.tags, room.notices, room.safety, room.crowd, room]: (n as Node).queue_free()
	scene.visits = null
	await process_frame

## SEN-C-542 (V-2255): the voice team's stand-in as the scene row reads it, in a team of two, its invite card `card`.
class TeamStandIn extends Node:
	signal changed
	signal card_changed
	var card: Control
	var inside := true
	func shows() -> bool: return true
	func in_team() -> bool: return inside
	func members() -> Array: return [{"handle": "me"}, {"handle": "leo"}]
	func anyone_speaking() -> bool: return false
	func banned() -> bool: return false
	func can_speak() -> bool: return true   # SEN-C-642: the mic key's lock reads can_speak() (banned or a listen-only grant)
	func microphone_on() -> bool: return false
	func microphone_refused() -> bool: return false
	func speaking(_h: String) -> bool: return false
	func self_handle() -> String: return "me"
	func invite_card() -> Control: return card if is_instance_valid(card) else null

## SEN-C-542 (V-2255): on one's own farm with the guide bar up, in a voice team the team pill and mic key stay under the
## place chip and the guide bar moves under them (none covers another, the pill takes its own tap); the visit notice
## goes under both; the invite card up in the scene puts the guide aside, and it comes back where it was when it goes.
func _guide_under_team_row(farming: Node) -> void:
	var row: Control = scene._voice_row
	var guide: Control = farming.guide_card()
	var real_team: Node = row.get("team")
	var stand_in := TeamStandIn.new()
	root.add_child(stand_in)
	var alone: float = farming._tip_box.offset_top
	row.set("team", stand_in)
	row.call("sync")
	await process_frame
	await process_frame
	var box: Control = row.get("box")
	var keys := box.get_global_rect()
	var bar := guide.get_global_rect()
	_check(box.visible and guide.is_visible_in_tree() and bar.position.y >= keys.end.y and not bar.intersects(keys),
		"in a team the guide bar goes under the pill and mic key: %s / %s" % [bar, keys])
	_check(bar.position.y > scene._place_chip.get_global_rect().end.y, "both under the place chip")
	var pill: Control = row.get("pill")
	_check(not guide.get_global_rect().has_point(pill.get_global_rect().get_center()), "the pill's own tap is clear of the guide")
	var o := P0Online.new()
	o.transport = func(_m: Dictionary): pass
	scene._build_visits(null, o)
	var room: Node = scene.visits
	o._message(JSON.stringify({"t": "joined", "rejoined": false, "self": 1, "room": 1, "capacity": 9, "epoch": 1}))
	o._message(JSON.stringify({"t": "peer", "count": 2, "member": {"id": 4, "player": "ab12ab12ab12ab12", "name": "Leo"}}))
	await process_frame
	var notice: Rect2 = room.notices._panel.get_global_rect()
	_check(room.notices.current_text() == "Leo is visiting" and not notice.intersects(guide.get_global_rect()) and not notice.intersects(keys),
		"the visit notice clear of the guide bar and the team row: %s" % notice)
	room.stop()
	for n in [room.tags, room.notices, room.safety, room.crowd, room]: (n as Node).queue_free()
	scene.visits = null
	var card := Control.new()
	row.add_child(card)
	stand_in.card = card
	scene._place_guide()
	_check(not guide.visible, "the invite card up in the scene: the guide bar steps aside")
	card.queue_free()
	await process_frame
	scene._place_guide()
	_check(guide.visible and guide.get_global_rect().position.y >= keys.end.y, "the card gone: the guide bar back under the row")
	stand_in.inside = false
	row.call("sync")
	await process_frame
	_check(not box.visible and is_equal_approx(farming._tip_box.offset_top, alone), "out of the team: the guide bar back up (%s)" % alone)
	row.set("team", real_team)
	stand_in.queue_free()
	await process_frame

## C-61 (C-59#242): seven and more kinds of items with coins stay on screen. The bar shows the first five, the Bag
## the rest; the coins sit in the top bar, which keeps inside the screen.
## C-108 (C-85 ①: the HUD avatar opens the profile): row 1 of the top bar is ‹, the C-H1 avatar, Energy and coins; the
## place capsule is row 2 under it. The avatar opens the profile over the parcel (its HUD hides, its touches stop), with
## the parcel as My farm; the card and Android Back close it.
func _profile_from_avatar(farming: Node) -> void:
	var avatar: Button = scene._header.get_node_or_null("Avatar")
	_check(avatar != null and avatar.get_script() == load("res://scenes/ui_kit/ui_hud_avatar.gd") and avatar.get_index() == 1 and avatar.size == Vector2(52, 52), "the top bar's avatar: Ø52, after Back")
	var head: Rect2 = scene._header.get_global_rect()
	var place: Rect2 = scene._place_chip.get_global_rect()
	# C-186 (C-185 §3.1 B): one line, under the coins at the right, 12 in.
	_check(is_equal_approx(place.end.x, farming._ui.get_global_rect().end.x - 12.0) and place.position.y >= head.end.y and place.position.x >= 12.0,
		"the place bar is row 2, 12 in from the right: %s under %s" % [place, head])
	_check(scene._title.custom_minimum_size.x > 0.0 and place.size.x < farming._ui.size.x - 24.0, "as wide as its lines: %s" % place)
	avatar.pressed.emit()
	await process_frame
	# MS-21 (C-211): the profile fades in over the parcel (160); its touches stop at once, the HUD goes once covered.
	_check(scene.profile_open() and scene._profile.modulate.a < 1.0 and scene._canvas.visible
		and scene._controls.process_mode == Node.PROCESS_MODE_DISABLED, "the avatar opens the profile fading in over the HUD; touches stop")
	await create_timer(0.3).timeout
	_check(scene.profile_open() and is_equal_approx(scene._profile.modulate.a, 1.0) and not scene._canvas.visible,
		"faded in, the parcel's HUD hides")
	var page: Control = scene._profile.top()
	_check(page.get_script() == load("res://scenes/dynamic_farm/parcel_profile_page.gd") and page.farm_card != null, "the profile shows My farm")
	var expected: String = scene._data.address if not str(scene._data.get("address", "")).is_empty() else str(scene._data.get("name", ""))
	_check(page.farm_card.find_child("FarmName", true, false).text == expected, "its card is this parcel: %s" % expected)
	var leaving: Control = scene._profile
	_check(scene.close_modal() and not scene.profile_open(), "Android Back closes the profile")
	await process_frame
	_check(scene._canvas.visible and scene._controls.process_mode == Node.PROCESS_MODE_INHERIT, "the HUD and touches come back")
	_check(is_instance_valid(leaving) and leaving.modulate.a < 1.0 and leaving.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"the profile fades out over the parcel (MS-21), taking no touches")
	_check(scene.open_profile() == null, "a new profile waits for the one fading out (its pages and locale still there)")
	await create_timer(0.3).timeout
	_check(not is_instance_valid(leaving) and scene.get_node_or_null(^"ProfileLayer") == null, "faded out, it and its layer are gone")
	avatar.pressed.emit()
	await process_frame
	scene._profile.top().farm_pressed.emit()
	await process_frame
	_check(not scene.profile_open() and scene._canvas.visible, "the farm card closes it too: home is here")
	var now := 1_000_000
	var farm := {"crops": {"1,1": {"crop": "crop_carrot", "ripe_at": now + 3 * 3600000 + 32 * 60000}}}
	_check(scene.home_status(farm, now).text == "Carrots ready in 3h 32m", "status: %s" % scene.home_status(farm, now))
	farm.crops["2,2"] = {"crop": "crop_carrot", "ripe_at": now - 1}
	_check(scene.home_status(farm, now) == {"text": "Carrots ready to harvest", "ready": true}, "ready: the main farm's line, deep green")
	_check(scene.home_status({}, now).text == "", "nothing sown: no status line")
	var dry := {"crops": {"1,1": {"crop": "crop_carrot", "planted_at": now, "ripe_at": ParcelFarm.NEVER, "watered_at": null}}}
	_check(scene.home_status(dry, now).text == "", "a dry crop is not growing (C-151): no status line")
	dry.crops["2,2"] = {"crop": "crop_carrot", "ripe_at": now + 60 * 60000, "watered_at": now}
	_check(scene.home_status(dry, now).text == "Carrots ready in 1h", "the watered one is: %s" % scene.home_status(dry, now))

func _full_bag(farming: Node) -> void:
	var save: Dictionary = farming.farm.duplicate(true)
	save.coins = 1234
	save.bag.merge({"stone": 3, "wild_herb": 2, "wood": 4, "blueprint_coop": 1})
	farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
	await process_frame
	var screen: Rect2 = farming._ui.get_global_rect()
	var ids: Array = farming.bag_ids()
	var shown: Array = farming._bar.slots.map(func(slot): return slot.id)
	_check(ids.size() == 8 and farming._bar.slot_count == 4 and shown == farming.bar_items() and shown.has("wild_herb")
		and shown.all(func(id): return id in farming.tool_items() or id in farming.feed_items()),
		"8 kinds of items: the quick bar shows the tools and feeds only (C-302 R3): %s of %s" % [shown, ids])
	_check(screen.encloses(farming._bar.get_global_rect()), "the quick bar stays on screen: %s in %s" % [farming._bar.get_global_rect(), screen])
	await create_timer(0.5).timeout   # MS-03: the coins roll up to 1234
	_check(screen.encloses(scene._header.get_global_rect()) and scene._coins.text == "1234", "the top bar with 1234 coins stays on screen: %s" % scene._header.get_global_rect())
	await _coins_fit(farming, screen)
	farming.open_bag("", "items")
	await process_frame
	var items: Array = ids.filter(func(id): return not str(id).begins_with("blueprint_"))
	_check(farming._bag_slots.keys() == items and items.size() < ids.size() and farming._slots.get_child_count() == 9,
		"the Bag's Items page lists all 9 but the blueprints (C-302 R2): %s" % [farming._bag_slots.keys()])
	farming.close_bag()

## C-633 (SEN-C-622 §4 item 2): 5 and more digits no longer push the coins capsule into the 8 px margin (12850 reached
## about 358, 6 digits 367 on a 360 screen): the number is the most exact that fits (whole, then `12.8k`, then `12k`;
## cut down, never rounded up); the capsule's right edge stays 8 from the side, clear of the task button, and the row's
## keys and their order are as they were. A rise rolls through the short numbers to the new one.
func _coins_fit(farming: Node, _wide: Rect2) -> void:
	var F = scene.get_script()
	var was := root.size
	root.size = Vector2i(360, 780)   # the game's 360-wide view (C-622: 12850 reached about 358 there)
	await process_frame
	await process_frame
	var screen: Rect2 = farming._ui.get_global_rect()
	_check(is_equal_approx(screen.size.x, 360.0), "C-633: the farm on a 360 screen (%s)" % screen)
	for case in [[999, true, "999"], [10000, true, "10k"], [12850, true, "12.8k"], [12850, false, "12k"], [99999, true, "99.9k"],
			[99999, false, "99k"], [100000, true, "100k"], [128500, true, "128k"], [999999, true, "999k"], [1_000_000, true, "1M"],
			[1_250_000, true, "1.2M"], [1_250_000, false, "1M"], [99_999_999, true, "99.9M"], [1_500_000_000, true, "1.5B"]]:
		_check(F.short_number(case[0], case[1]) == case[2], "C-633: %d short%s reads %s (%s)"
			% [case[0], "" if case[1] else " and whole", case[2], F.short_number(case[0], case[1])])
	var keys: Array = scene._header.get_children().map(func(n: Node) -> String: return str(n.name))
	for case in [[9999, ["9999"]], [12850, ["12.8k", "12k"]], [99999, ["99.9k", "99k"]], [128500, ["128k"]], [999999, ["999k"]],
			[99_999_999, ["99.9M", "99M"]]]:
		var coins: int = case[0]
		var save: Dictionary = farming.farm.duplicate(true)
		save.coins = coins
		farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
		await create_timer(0.5).timeout   # MS-03: the roll ends on the new number
		var cap: Rect2 = scene._coins_capsule.get_global_rect()
		var task: Rect2 = farming.task_button.get_global_rect()
		_check(scene._coins.text in case[1] and int(scene._coins.get_meta(&"_coins_shown")) == coins,
			"C-633: %d coins show %s (one of %s)" % [coins, scene._coins.text, case[1]])
		_check(cap.end.x <= screen.end.x - UiTokens.SPACE_S4 + 0.5 and cap.position.x >= task.end.x + UiTokens.SPACE_S2 - 0.5
			and is_equal_approx(cap.size.y, 32.0),
			"C-633: with %d coins the capsule keeps 8 from the side and clear of the task button (%s, task %s)" % [coins, cap, task])
	_check(scene._header.get_children().map(func(n: Node) -> String: return str(n.name)) == keys,
		"C-633: the top bar keeps its keys and their order: %s" % [keys])
	root.size = Vector2i(480, 780)   # with more room the number shows whole
	await process_frame
	await process_frame
	_check(scene.coins_text(128500) == "128500", "C-633: where it fits, 128500 shows whole (%s)" % scene.coins_text(128500))
	var big: Dictionary = farming.farm.duplicate(true)
	big.coins = 128500
	farming._adopt({"ok": true, "farm": big, "farm_version": farming.farm_version})
	await create_timer(0.5).timeout
	_check(scene._coins.text == "128500", "C-633: … and the capsule says so on the wider screen (%s)" % scene._coins.text)
	root.size = Vector2i(360, 780)
	await process_frame
	await process_frame
	var narrowed: Rect2 = scene._coins_capsule.get_global_rect()
	_check(scene._coins.text == "128k" and narrowed.end.x <= screen.end.x - UiTokens.SPACE_S4 + 0.5,
		"C-633 (V-2185): back on 360 the capsule picks 128k again and keeps 8 from the side (%s, %s)" % [scene._coins.text, narrowed])
	# V-2185: the first save of an entry comes before Energy is shown (energy_now() was {} on the empty farm): the text
	# picked then is picked again once Energy shows, so the capsule never stays past the margin.
	scene._coins_capsule.visible = false
	farming.energy_chip.visible = false
	big.coins = 12850
	farming._adopt({"ok": true, "farm": big, "farm_version": farming.farm_version})
	var first: String = scene._coins.text
	for i in 3: await process_frame
	var entered: Rect2 = scene._coins_capsule.get_global_rect()
	var task_at: Rect2 = farming.task_button.get_global_rect()
	_check(farming.energy_chip.visible and scene._coins.text in ["12.8k", "12k"] and entered.end.x <= screen.end.x - UiTokens.SPACE_S4 + 0.5
		and entered.position.x >= task_at.end.x + UiTokens.SPACE_S2 - 0.5,
		"C-633 (V-2185): entered with 12850 before Energy showed (`%s` then), it reads %s and keeps 8 from the side (%s)" % [first, scene._coins.text, entered])
	var save: Dictionary = farming.farm.duplicate(true)
	save.coins = 12850
	farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
	await create_timer(0.5).timeout
	save.coins = 15000
	farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
	await process_frame
	_check(UiMotion.rolling(scene._coins) and float(scene._coins.text.trim_suffix("k")) >= 12.0,
		"C-633: a rise from 12.8k rolls through the short numbers (MS-03): %s" % scene._coins.text)
	await create_timer(0.5).timeout
	_check(scene._coins.text == "15k", "C-633: … to 15k (%s)" % scene._coins.text)
	save.coins = 1234
	farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
	await create_timer(0.5).timeout
	_check(scene._coins.text == "1234", "C-633: back under 10000 the number is whole again (%s)" % scene._coins.text)
	root.size = was
	await process_frame

## C-262 (V-836, V-823): the kitchen QA save's eight kinds — the hoe, the pail, carrots, wild herbs, cabbage, potato and
## two dishes — all show in the farm's bag (before C-231 named them, cabbage and potato were left out); eating one dish
## keeps the others where they were although the reply's keys come back sorted.
func _kitchen_bag(farming: Node) -> void:
	var save: Dictionary = farming.farm.duplicate(true)
	save.bag = {"hoe_starter": 1, "pail": 1, "crop_carrot": 6, "wild_herb": 6, "crop_cabbage": 2, "crop_potato": 2,
		"dish_herbal_tea@good": 1, "dish_carrot_cake": 1}
	farming._adopt({"ok": true, "farm": save, "farm_version": farming.farm_version})
	await process_frame
	farming.open_bag("", "items")
	await process_frame
	var ids: Array = farming.bag_ids()
	_check(ids == ["hoe_starter", "pail", "crop_carrot", "crop_potato", "crop_cabbage", "wild_herb", "dish_herbal_tea@good", "dish_carrot_cake"],
		"all 8 kinds in the bag, the farm's lead first, then as they came: %s" % [ids])
	_check(farming._bag_slots.size() == 8 and farming._bag_slots.has("crop_cabbage") and farming._bag_slots.has("crop_potato"),
		"the Bag shows cabbage and potato too (%s)" % [farming._bag_slots.keys()])
	var sorted: Dictionary = save.duplicate(true)
	sorted.bag = {"crop_cabbage": 2, "crop_carrot": 6, "crop_potato": 2, "dish_carrot_cake": 1, "hoe_starter": 1, "pail": 1, "wild_herb": 6}
	farming._adopt({"ok": true, "farm": sorted, "farm_version": farming.farm_version})
	await process_frame
	var kept := ids.filter(func(id: String) -> bool: return id != "dish_herbal_tea@good")
	_check(farming.bag_ids() == kept, "eating the tea moves nothing else: %s" % [farming.bag_ids()])
	farming.close_bag()
	await process_frame

## C-148: a save short of Energy: the chip, the amber key that opens P0's Energy card instead of sending, its tiles,
## and the chip's panel. SEN-C-628: the cottage's door offers no Rest; a Coffee from Jasmine (+60) brings Energy back.
## SEN-C-629 (LOCK-09 复议, SEN-Q-976): the card's fourth tile is the Coffee (Free at Jasmine / 1 in bag / Next in …), its
## Open bag opens the bag on the Coffee, whose key drinks it (`Drink · +60 Energy`); the panel has no Rest count; Show on
## map leaves for the map, asking it to open on Washington Square's pin.
func _energy_short_and_rest() -> void:
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var now: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var seeded := ParcelFarm.empty_state()
	# C-150 save: the cottage is building 1 of the building list (house is only its mirror for older clients).
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1, "seed_carrot": 3}
	seeded.energy = {"value": 1, "at": now, "rested_on": null}
	var energy_dir := dir + "_energy"
	DirAccess.make_dir_recursive_absolute(energy_dir)
	var file := FileAccess.open(energy_dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	var store := LocalStore.new(raw.block_id, energy_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var farming := await _open(store)
	var chip: UiEnergyChip = scene._header.get_node_or_null("Energy")
	_check(chip != null and chip.visible and chip.get_index() == scene._avatar.get_index() + 1 and chip.clay,
		"the top bar shows the clay Energy capsule on the avatar's right (C-186)")
	_check(chip.value_label.text == "1/200" and chip.regen_text().begins_with("+1 in "), "the chip: 1/200, +1 in m:ss: %s %s" % [chip.value_label.text, chip.regen_text()])
	var screen: Rect2 = farming._ui.get_global_rect()
	_check(screen.encloses(scene._header.get_global_rect()), "the top bar with the chip stays on screen: %s" % scene._header.get_global_rect())
	var cell := _free_cell(data, farming)
	_check(await _key(farming, cell) == ["Till", "Need 2 Energy", UiSceneAction.State.INSUFFICIENT], "short: the key turns amber, Need 2 Energy (LOCK-10)")
	_check(chip.state() == UiHud.Energy.LOW, "short of the next action the chip is amber too (LOCK-06)")
	var version: int = farming.farm_version
	farming._key.pressed_down.emit()
	await process_frame
	_check(farming.energy_modal == "card" and farming.farm_version == version and not farming.busy, "the press opens the Energy card and sends nothing")
	var card := farming._ui.find_child("EnergyCard", true, false) as UiEnergyCard
	_check(card != null and (card.find_child("Fact", true, false) as Label).text == "Till needs 2 Energy · you have 1",
		"the card says what it needs and what there is (LOCK-09)")
	var tiles := card.find_children("*", "UiEnergyTile", true, false)
	var on := tiles.filter(func(t): return t.available)
	_check(tiles.size() == 4 and on.size() == 1, "four RECOVER tiles; only the Coffee can be used here: %d" % on.size())
	_check(_tile_texts(card, 3) == ["Coffee", "Free at Jasmine", "Show on map"], "the fourth tile, Rest's before, is Jasmine's Coffee: %s" % [_tile_texts(card, 3)])
	_check(not card.find_children("*", "Label", true, false).any(func(l: Label): return l.text.contains("Rest")), "no Rest on the card")
	_check(card.find_child("Free", true, false) is UiCommandButton, "one button: Free to do now")
	card.free_pressed.emit()
	await process_frame
	_check(farming.energy_modal == "", "Free to do now closes it")
	# SEN-C-628: no Rest at the cottage's door any more: the key there is the cottage's own refusal and sends nothing.
	var door = load("res://modules/dynamic_farm/parcel_space.gd").door_cell(farming.farm)
	var at_door := await _key(farming, door)
	_check(at_door[0] != "Rest" and at_door[1] == "House here", "at the cottage's door: no Rest (%s)" % [at_door])
	version = farming.farm_version
	await _press(farming, door)
	_check(farming.farm_version == version and farming.energy_value() == 1, "a press at the door sends nothing")
	# Jasmine's Coffee (her greeting sends this, SEN-C-629; test_parcel_coffee.gd): one cup in the bag.
	_check((await farming.send({"type": "claim_coffee"}, 0.0, false)).get("ok", false), "Jasmine's Coffee is claimed")
	farming.open_energy_card(2, "Till")
	await process_frame
	card = _energy_card(farming)
	_check(_tile_texts(card, 3) == ["Coffee", "1 in bag", "Open bag"], "a cup in the bag: 1 in bag / Open bag (%s)" % [_tile_texts(card, 3)])
	card.find_children("*", "UiEnergyTile", true, false)[3].pressed.emit()
	await process_frame
	_check(farming.energy_modal == "" and farming.bag_open() and farming.bag_selected == "drink_coffee",
		"Open bag opens the bag on the Coffee (%s)" % farming.bag_selected)
	_check(farming._picked_name.text == "Coffee ×1" and farming._eat.visible and farming._eat.label == "Drink · +60 Energy"
		and farming._eat.reason == "", "its name line and key: Coffee ×1, Drink · +60 Energy (%s / %s)" % [farming._picked_name.text, farming._eat.label])
	var slot: UiBagSlot = farming._bag_slots.get("drink_coffee")
	_check(slot != null and slot.item.get("icon") == UiArt.item("coffee"), "the slot shows the new Coffee art")
	farming.eat_selected()
	_check(await _wait_for(func(): return farming.energy_value() == 61), "the Coffee drunk: 1 -> 61 (%d)" % farming.energy_value())
	_check(not farming.farm.bag.has("drink_coffee") and farming.bag_selected == "" and not farming._eat.visible,
		"the Coffee is gone from the bag; nothing picked, no key")
	farming.close_bag()
	await process_frame
	farming.open_energy_card(2, "Till")
	await process_frame
	card = _energy_card(farming)
	_check(_tile_texts(card, 3) == ["Coffee", "Next in 4h", ""] and not (card.find_children("*", "UiEnergyTile", true, false)[3]).available,
		"just taken: grey Next in 4h, no guide (%s)" % [_tile_texts(card, 3)])
	farming.close_energy()
	await process_frame
	_check(await _key(farming, cell) == ["Till", "2 Energy", UiSceneAction.State.DEFAULT], "with Energy again the key works")
	await create_timer(0.5).timeout   # SEN-C-628: the refused door press's toast and key settle before the bar's place is read
	var bar_rest: float = farming._bar.position.y
	chip.pressed.emit()
	await process_frame
	var panel := farming._ui.find_child("EnergyPanel", true, false) as UiEnergyCard
	_check(farming.energy_modal == "panel" and panel != null, "a tap on the chip opens P0's Energy panel")
	_check(not panel.find_children("*", "Label", true, false).any(func(l: Label): return l.text.begins_with("Rest")),
		"SEN-C-629: the panel has no Rest count")
	await create_timer(0.4).timeout
	_check(not farming._bar.visible, "C-186 G-02 / M-16: the quick bar slides away under the panel")
	_check(scene.close_modal() and farming.energy_modal == "", "Back closes it")
	await create_timer(0.5).timeout
	_check(farming._bar.visible and is_equal_approx(farming._bar.position.y, bar_rest),
		"the quick bar comes back to its place (%s, was %s)" % [farming._bar.position.y, bar_rest])
	# Show on map (LOCK-08): with the cooldown over and no cup, the tile guides to Jasmine; the farm leaves for the map.
	farming.farm.coffee_at = farming.server_now() - 5 * 3600000
	farming.open_energy_card(2, "Till")
	await process_frame
	card = _energy_card(farming)
	_check(_tile_texts(card, 3) == ["Coffee", "Free at Jasmine", "Show on map"], "4 h on: Free at Jasmine again")
	var town_entry: GDScript = load("res://scenes/dynamic_farm/town_entry.gd")
	var left := [false]
	scene.back_requested.connect(func(): left[0] = true)
	var at: Vector3 = scene._walk.position
	card.find_children("*", "UiEnergyTile", true, false)[3].pressed.emit()
	await process_frame
	_check(farming.energy_modal == "" and left[0] and town_entry.focus_asked() and scene._walk.position == at,
		"Show on map closes the card and leaves for the map, asking for Washington Square's pin; the player stays")
	town_entry.take_focus()
	scene.queue_free()
	await process_frame

## SEN-C-629: the Energy card open now (one closed a moment ago may still be fading out under it).
func _energy_card(farming: Node) -> UiEnergyCard:
	var cards: Array = farming._ui.find_children("EnergyCard", "UiEnergyCard", true, false).filter(func(c: Node): return not c.is_queued_for_deletion())
	return cards.back() if not cards.is_empty() else null

## SEN-C-629: an Energy card tile's lines (label, fact, guide), as drawn.
func _tile_texts(card: UiEnergyCard, index: int) -> Array:
	if card == null: return []
	var tiles := card.find_children("*", "UiEnergyTile", true, false)
	if index >= tiles.size(): return []
	var labels: Array = tiles[index].find_children("*", "Label", true, false).map(func(l: Label): return l.text)
	while labels.size() < 3: labels.append("")
	return [labels[0], labels[1], str(labels[2]).trim_suffix(" ›")]

## Waits up to ten seconds for `done` (a reply on its way).
func _wait_for(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 10000
	while not done.call() and Time.get_ticks_msec() < deadline: await process_frame
	return done.call()

## C-148: away for a while, the Energy that came back by server time is there on return (offline regen).
func _energy_comes_back() -> void:
	var energy_dir := dir + "_energy"
	var store := LocalStore.new(raw.block_id, energy_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var before := int(store.read().farm.energy.value)
	shift[0] += 8 * 60000 + 1000
	var farming := await _open(store)
	_check(farming.energy_value() == before + 2, "8 minutes away: +2 (%d -> %d)" % [before, farming.energy_value()])
	_check(scene._header.get_node("Energy").value_label.text == "%d/200" % (before + 2), "the chip shows it")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(energy_dir): DirAccess.remove_absolute(energy_dir.path_join(name))
	DirAccess.remove_absolute(energy_dir)

## The guide's card text on screen (C-35), "" when it is hidden.
## C-228: the book, the type's Place starts its preview; true when that preview is up. C-302: the book is the bag's
## Blueprints page (no Blueprints key).
func _place_from_book(type: String) -> bool:
	if not scene.book_open(): scene.open_book()
	await process_frame
	var book = scene._book
	if book == null or not book.keys.has(type):
		return false
	book.keys[type].pressed.emit()   # as a tap: a grey key only shakes
	await process_frame
	return scene._placement != null and scene._placement.type == type

## C-281: the Sow card names the seed the key sows: Corn Seeds once picked in the bag, Carrot Seeds again once the
## carrot's are picked back (the bag lends corn seeds for this, then drops them; the key then sows a carrot as before).
func _sow_line_follows_seed(farming: Node) -> void:
	# SEN-C-776: the Sow step comes once a well stands; one stands in (for the guide only) while the seed lines are checked.
	var kept: Dictionary = farming.farm
	var with_well: Dictionary = kept.duplicate(true)
	with_well.buildings.append({"id": 99, "type": "well", "model": "well", "x": 1000, "y": 1000, "width": 1, "depth": 1, "rotation": 0, "built_at": 0})
	farming.farm = with_well
	farming._refresh_tip()
	farming.farm.bag["seed_corn"] = 2
	for seed: String in ["seed_corn", "seed_carrot"]:
		farming.open_bag()
		await process_frame
		farming.select_bag_item(seed)
		farming.close_bag()
		await process_frame
		var line := "Press Sow to plant %s in your soil." % ("Corn Seeds" if seed == "seed_corn" else "Carrot Seeds")
		_check(farming.sow_seed == seed and farming.tip_step == "sow" and _tip(farming) == line,
			"C-281: %s picked, the Sow card reads %s (%s)" % [seed, line, _tip(farming)])
		# C-287 (G10): the Seeds end names the seed picked and counts it as the bag does.
		var shows := ["Corn", "×2", 1.0] if seed == "seed_corn" else ["Carrot", "×3", 1.0]
		_check(_seeds_end(farming) == shows, "C-287: %s picked, the Seeds end reads %s (%s)" % [seed, shows, _seeds_end(farming)])
	farming.farm.bag.erase("seed_corn")
	kept.bag = farming.farm.bag
	farming.farm = kept
	farming._refresh_tip()
	farming._draw_bag()
	await create_timer(0.4).timeout

## C-683 (C-236's V-832: `+2 Timber` rose over the top guide bar): with the card up, a gather's two lines from a drop
## right under the bar start lower, so that risen they stay FLOAT_GUIDE_GAP under it; from lower down they start where
## the drop is, as before. The lines made here are taken down again (the real gather's lines follow).
func _floats_under_guide(farming: Node, item: String, energy: int) -> void:
	var origin: Vector2 = farming._ui.get_global_rect().position
	var bar_bottom: float = farming._tip.get_global_rect().end.y - origin.y
	var x: float = farming._ui.size.x * 0.5
	var low := Vector2(x, bar_bottom + 400.0)
	_check(farming._tip.is_visible_in_tree() and farming.float_clear_of_guide(low, 2) == low,
		"C-683: a drop well under the guide bar floats from where it is")
	var high := Vector2(x, bar_bottom + 10.0)
	_check(farming.float_clear_of_guide(high, 2).y > high.y, "C-683: a drop just under the guide bar floats from lower down")
	farming._gather_floats({item: 2}, energy, high, false)
	var lines: Array = [farming._ui.get_node_or_null("Gain_" + item), farming._ui.get_node_or_null("EnergyFloat")]
	_check(lines.all(func(l): return l is UiGainFloat), "C-683: the item and Energy lines are up")
	if lines.all(func(l): return l is UiGainFloat):
		var tops: Array = lines.map(func(l: UiGainFloat) -> float: return l.position.y - UiTokens.MOTION_FLOAT_TEXT_RISE)
		_check(tops.all(func(top: float) -> bool: return top >= bar_bottom + farming.FLOAT_GUIDE_GAP - 0.5)
			and lines.all(func(l: UiGainFloat) -> bool: return l.size.y <= UiGainFloat.LINE_HEIGHT)
			and tops[0] < tops[1], "C-683: risen, both lines stay under the guide bar (%.1f), the item's on top (%s)" % [bar_bottom, tops])
	for l in lines: if l is Node: (l as Node).free()
	farming._gain_lines.clear()
	farming._float_batch = {}

func _tip(farming: Node) -> String:
	return farming._tip.tip if farming._tip.visible else ""

## C-287 (G10): the Seeds end as shown: [its name, its count, its icon's opacity].
func _seeds_end(farming: Node) -> Array:
	var end: Button = farming._bar.seeds_end()
	return [(end.get_node("Label") as Label).text, (end.get_node("Quantity") as Label).text, (end.get_node("Icon") as Control).modulate.a]

## Stands the player on open ground just beside gatherable `index`, facing it (as test_outer_gather_scene).
func _stand_by(farming: Node, index: int) -> bool:
	var object: Dictionary = farming.gatherables[index]
	var box: AABB = object.box
	for step in 24:
		var out := Vector3(cos(TAU * step / 24.0), 0, sin(TAU * step / 24.0))
		for reach: float in [0.35, 0.5]:
			var p: Vector3 = object.origin + out * (maxf(box.size.x, box.size.z) * 0.5 + reach)
			p.y = 0.0
			var dx := maxf(maxf(box.position.x - p.x, p.x - box.end.x), 0.0)
			var dz := maxf(maxf(box.position.z - p.z, p.z - box.end.z), 0.0)
			if not scene._walk.clear_position(p) or Vector2(dx, dz).length() > farming.GATHER_REACH_M: continue
			scene._walk.position = p
			scene._actor.position = p
			scene._facing = -out
			return true
	return false

## C-287 (G03): while the first carrot grows the card teaches gathering: it names the marked tree or rock, what it gives
## and its Energy, and the arrow points at it; beside it the card says to press the key's verb and the arrow goes. The
## held key gathers it: the gain floats up, and the step is done (quiet again while the carrot grows). The player is put
## back where they stood.
func _gather_taught(farming: Node) -> void:
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	var marked := int(farming.guide_target.get("object", -1))
	_check(marked >= 0 and str(farming.gatherables[marked].kind) in ["tree", "rock"], "C-287: the guide marks a tree or a rock (%s)" % [farming.guide_target])
	if marked < 0: return
	var kind := str(farming.gatherables[marked].kind)
	# [the walk line's verb, the key's verb, the item, how many, Energy] (SEN-Q-342).
	var words: Array = {"tree": ["chop", "Chop", "Timber", 2, 3], "rock": ["break", "Break", "Stone", 1, 2]}[kind]
	var walk_line := "Walk to the marked %s by your yard and %s it for %s (%d Energy)." % [kind, words[0], words[2], words[4]]
	_check(farming.tip_step == "gather" and _tip(farming) == walk_line, "C-287: the card names the marked %s: %s" % [kind, _tip(farming)])
	_check(farming.pointer.visible, "C-287: the arrow points at it")
	# V-995: the arrow stays above the action key and the second action's capsule (C-302; a target below the screen
	# waited behind the key), drawn over the bottom controls and under the card.
	var key_top: float = farming._keys.get_global_rect().position.y
	var second: Control = farming._second
	if second.is_visible_in_tree(): key_top = minf(key_top, second.get_global_rect().position.y)
	_check(farming.pointer.position.y <= key_top and farming.pointer.get_index() > farming._keys.get_index()
		and farming.pointer.get_index() > farming._bar.get_index() and farming.pointer.get_index() > farming.phone_button.get_index()
		and farming.pointer.get_index() < farming._tip_box.get_index(),
		"C-287: the arrow is above the key row (%s <= %s) and drawn over the bottom controls" % [farming.pointer.position.y, key_top])
	var aimed: Vector2 = farming.pointer.target
	farming.pointer.point_at(Vector2(180, 5000), Rect2(0, 100, 360, 400))
	_check(farming.pointer.position.y <= 500.0 - farming.pointer.EDGE_IN and not farming.pointer.on_screen
		and is_equal_approx(farming.pointer.rotation, 0.0), "C-287: a target below the screen keeps its arrow at the bottom edge, pointing down")
	farming.pointer.point_at(aimed, Rect2(0, 100, 360, 400))
	# V-987: a parcel with nothing to gather (an outer layout of another recipe version) is not taught to.
	var kept: Array = farming.gatherables
	farming.gatherables = []
	farming._refresh_tip()
	_check(farming.tip_step == "" and not farming.pointer.visible, "C-287: nothing to gather, no gather step (%s)" % farming.tip_step)
	farming.gatherables = kept
	farming._refresh_tip()
	_check(farming.tip_step == "gather" and int(farming.guide_target.get("object", -1)) >= 0, "C-287: the gather step is back with the trees and rocks")
	var back: Vector3 = scene._walk.position
	var facing: Vector3 = scene._facing
	_check(_stand_by(farming, marked), "C-287: the player can stand by the marked %s" % kind)
	farming.picked = null   # walked there with the stick, which lets go of a tapped cell
	for _i in 3: await process_frame
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	var press_line := "Press %s for %d %s (%d Energy)." % [words[1], words[3], words[2], words[4]]
	_check(farming._key.verb == words[1] and _tip(farming) == press_line and not farming.pointer.visible,
		"C-287: beside it the key reads %s, the card says to press it, the arrow goes (%s / %s)" % [words[1], farming._key.verb, _tip(farming)])
	var floats := []
	var item := str(farming.gatherables[marked].item)
	_floats_under_guide(farming, item, words[4])
	var had := int(farming.farm.bag.get(item, 0))   # C-290: the yard tree cleared earlier gave Timber too
	farming._key.pressed_down.emit()   # held down: every hit
	await process_frame
	var deadline := Time.get_ticks_msec() + 20000
	while (farming.busy or farming.swinging) and Time.get_ticks_msec() < deadline:
		for text in _floats(farming): if not text in floats: floats.append(text)
		await process_frame
	farming._key.released.emit()
	for _i in 3: await process_frame
	_check(int(farming.farm.bag.get(item, 0)) == had + words[3] and ("+%d %s" % [words[3], words[2]]) in floats,
		"C-287: the %s gives %d %s, which floats up (%s)" % [kind, words[3], words[2], floats])
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(_tip(farming) == "" and not farming.pointer.visible, "C-287: gathered, the step is done: quiet while the carrot grows (%s)" % _tip(farming))
	deadline = Time.get_ticks_msec() + 6000
	while farming.gather_stage.active() and Time.get_ticks_msec() < deadline: await process_frame
	scene._walk.position = back
	scene._actor.position = back
	scene._facing = facing
	await process_frame

## C-302: the second action's capsule verb while it shows, else "".
func _second_verb(farming: Node) -> String:
	return str(farming._second.verb) if farming._second.visible else ""

## Texts of the gain floats on screen.
func _floats(farming: Node) -> Array:
	return farming._ui.get_children().filter(func(n): return n is UiGainFloat).map(func(n): return n.text)

func _flights(farming: Node) -> int:
	return farming._ui.get_children().filter(func(n): return n is UiRewardFly).size()

## id -> quantity on the quick bar.
func _bar_counts(farming: Node) -> Dictionary:
	var counts := {}
	for slot in farming._bar.slots:
		if slot is Dictionary and slot.has("id"): counts[slot.id] = slot.quantity
	return counts

## House placement (C-33) holds the farming UI: no key, no quick bar, the drawer closed. C-302 (SEN-C-294 R1): no
## Blueprints key (nothing beside the quick bar's left end: the stick's corner); the second action's capsule, when it
## shows, sits left of the key on its middle, clear of the key and the bar.
func _held(farming: Node) -> void:
	var key: Rect2 = farming._key.get_global_rect()
	var bar: Rect2 = farming._bar.get_global_rect()
	_check(scene.get("_build") == null and not scene.has_method("_bump_count"), "no Blueprints key on the farm")
	farming._show_second({"verb": "flatten", "refusal": "", "crop": "", "command": {"type": "flatten", "cell": "0,0"}})
	await process_frame
	var at: Rect2 = farming._second.get_global_rect()
	_check(farming._second.visible and farming._second.verb == "Flatten" and not at.intersects(key) and not at.intersects(bar)
		and at.end.x <= key.position.x and absf(at.get_center().y - key.get_center().y) <= 1.0 and at.position.x > key.position.x - 200.0,
		"the capsule sits left of the main key on its middle, clear of the key and the bar: %s / %s / %s" % [at, key, bar])
	farming._refresh_key()
	await process_frame
	farming._bar.bag_requested.emit()
	await process_frame
	farming.held = true
	await process_frame
	_check(not farming.bag_open() and not farming._keys.visible and not farming._bar.visible, "held: no key, no quick bar, bag closed")
	farming.held = false
	await process_frame
	_check(farming._keys.visible and farming._bar.visible, "released: key and quick bar back")

## The Bag end opens the UI v3 bag panel (C-105): the quick bar slides away (M-16) and comes back where it was; a
## slot shows its name; ✕, Back and a tap on the dimmed area close it.
func _bag_drawer(farming: Node) -> void:
	farming.blueprints_seen_path = dir.path_join("blueprints_seen.json")
	farming._bar.bag_requested.emit()
	await process_frame
	_check(farming.bag_open() and farming._bag.hero == UiArt.HERO_BAG, "Bag opens the bag panel, C-86's bag as its hero")
	# C-302 (D1): a blueprint can be placed and the Blueprints page has not shown it yet: the bag opens there.
	var tabs: UiPanelTabs = farming._bag.tabs()
	_check(farming.bag_tab == "blueprints" and tabs != null and tabs.selected == 1 and scene.book_open(), "C-302: new blueprints: the Bag end opens the Blueprints page")
	tabs.tab_selected.emit(0)
	await process_frame
	var ids: Array = farming._bag_slots.keys()
	_check(farming.bag_tab == "items" and ids == ["hoe_starter", "pail", "seed_carrot", "wood", "stone"] and farming._bag_slots.seed_carrot.item.qty == 3,
		"the Items page lists the bag without its blueprints (C-302 R2): %s" % [ids])
	_check(farming._slots.get_child_count() == 9 and farming._slots.columns == 3, "three rows of three round slots")
	farming._bag_slots.seed_carrot.tapped.emit("seed_carrot")
	# SEN-C-775 (R3): a seed's line says how much Farming its harvest gives now.
	_check(farming._picked_name.text == "Carrot Seeds ×3 · High XP" and farming.bag_selected == "seed_carrot"
		and farming._bag_slots.seed_carrot.state == UiBagSlot.State.SELECTED, "a tapped slot is selected and named (%s)" % farming._picked_name.text)
	await create_timer(0.35).timeout
	_check(not farming._bar.visible, "the quick bar is hidden while the bag is open (M-16)")
	var panel: UiModalPanel = farming._bag
	panel.close_button().pressed.emit()
	await process_frame
	_check(not farming.bag_open() and panel.closing, "✕ closes it")
	await create_timer(0.4).timeout
	_check(not is_instance_valid(panel), "…and the panel frees itself after its exit")
	var bar_rect: Rect2 = farming._bar.get_global_rect()
	var ui_rect: Rect2 = farming._ui.get_global_rect()
	_check(farming._bar.visible and is_equal_approx(farming._bar.modulate.a, 1.0)
		and absf(bar_rect.end.y - (ui_rect.end.y - UiTokens.SIZE_QUICK_BAR_BOTTOM)) <= BAR_REST_TOLERANCE_PX
		and absf(bar_rect.position.x - UiTokens.SIZE_QUICK_BAR_X) <= BAR_REST_TOLERANCE_PX,
		"the quick bar comes back at the bottom, where it was: %s in %s" % [bar_rect, ui_rect])
	# No long-press drag on this bar (no swap, Pin or Remove, C-74#39); a swipe up still opens the bag.
	var cell: UiItemCell = farming._bar.cells()[0]
	cell.gesture.emit({"kind": &"lift", "pos": cell.get_global_rect().get_center()})
	await process_frame
	_check(not farming._bar.is_lifted() and not farming._bar.is_dragging(), "a long press does not lift a slot")
	cell.gesture.emit({"kind": &"swipe_up", "pos": cell.get_global_rect().get_center()})
	await process_frame
	_check(farming.bag_open(), "a swipe up on a slot opens the bag")
	farming.close_bag()
	await process_frame
	farming._bar.slot_tapped.emit("seed_carrot")
	await process_frame
	_check(farming.bag_open() and farming.bag_selected == "seed_carrot", "a slot opens the bag on its item")
	_check(scene.is_back_navigation_locked() and not farming.bag_open() and not scene._back_sent, "Back closes the bag first, the farm stays")
	await process_frame
	# C-111: a tap on the dimmed area closes the bag. 0.4.2 used the scrim after close_bag() had cleared it: a
	# SCRIPT ERROR here, a native crash (SIGSEGV in Control::accept_event) in the release package.
	farming._bar.bag_requested.emit()
	await process_frame
	panel = farming._bag
	var scrim: Control = panel.scrim
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = scrim.get_global_rect().position + Vector2(40, 40)
	scrim.gui_input.emit(release)
	_check(not farming.bag_open() and farming._bag == null, "a tap on the dimmed area closes the bag")
	await create_timer(0.4).timeout
	_check(not is_instance_valid(scrim), "…and frees its scrim")

## C-33 on a fresh save (the welcome blueprint, no house): opening the blueprint book (C-228) while a press is still
## walking to its cell ends the walk and sends nothing; the player holds still under the book and the preview.
func _placement_takes_over() -> void:
	var house_dir := dir + "_house"
	var farming := await _open(LocalStore.new(raw.block_id, house_dir))
	farming.blueprints_seen_path = house_dir.path_join("blueprints_seen.json")
	# SEN-C-776 (R23, R25): the cottage, well and coop from the start, the gift's Timber and Stone pay for the well and the coop.
	_check(scene.get("_build") == null and farming._bar.blueprints == 3 and farming._bar.blueprint_disc().visible,
		"a fresh save: no Blueprints key; the Bag end's disc counts the cottage, the well and the coop (%d)" % farming._bar.blueprints)
	_check(_tip(farming) == "Open your Bag to place your first home.", "the guide's first card points at the Bag")
	var end: Rect2 = farming._bar.bag_end().get_global_rect()
	_check(farming.pointer.visible and farming.pointer.on_screen and absf(farming.pointer.target.x - end.get_center().x) <= 1.0
		and absf(farming.pointer.target.y - (end.position.y + 4.0)) <= 1.0,
		"C-302 (V-991 S3): the guide's arrow stands on the Bag end (%s / %s)" % [farming.pointer.target, end])
	var far := _free_cell(scene_data(), farming, [scene._walk.cell_at(scene._walk.position)])
	farming.pick(far)
	await process_frame
	var version: int = farming.farm_version
	farming._key.pressed_down.emit()
	for _i in 3: await process_frame
	var walking: bool = not scene._route.is_empty() and farming.busy
	farming._bar.bag_requested.emit()
	await process_frame
	_check(walking and scene.book_open() and farming.bag_tab == "blueprints", "the Bag end opens the bag on its Blueprints page")
	scene._book.keys["cottage"].pressed.emit()
	await process_frame
	var at: Vector3 = scene._walk.position
	for _i in 5: await process_frame
	_check(scene._placement != null and not scene.book_open() and scene._route.is_empty() and not farming.busy,
		"the book's Place opens the placement and gives up the walk")
	_check(_tip(farming) == "", "no card while the house is being placed")
	_check(scene._walk.position == at and farming.farm_version == version and farming.farm.tilled.is_empty(),
		"the player holds still and nothing was sent")
	scene.end_placement()
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(house_dir): DirAccess.remove_absolute(house_dir.path_join(name))
	DirAccess.remove_absolute(house_dir)

## SEN-C-833 (V-2933): a painted building's placement preview: the model keeps parcel_paint, and it and every mesh under it
## are see-through (transparency 0.4, the former 0.6 opacity) so the cells' green / red under it reads.
func _preview_see_through(p: Node) -> bool:
	var ghost: Node3D = p.get("_ghost") if p != null else null
	var meshes: Array = ghost.find_children("*", "GeometryInstance3D", true, false) if ghost != null else []
	if meshes.is_empty(): return false
	var model := meshes[0] as MeshInstance3D
	var paint := model.material_override as ShaderMaterial if model != null else null
	return paint != null and paint.shader != null and paint.shader.resource_path == "res://modules/dynamic_farm/parcel_paint.gdshader" \
		and meshes.size() >= 2 and meshes.all(func(m: GeometryInstance3D) -> bool: return is_equal_approx(m.transparency, 0.4))

## C-114: a successful Build grows the cottage in (P0Fence.pop_in) with a puff (P0Fence.dust, enlarged) at the middle
## and at each of the footprint's eight rim points; it settles at full size and the dust is gone in a second. Reopening the save
## builds the same house at full size with no dust.
func _house_pops_once() -> void:
	var house_dir := dir + "_pop"
	await _open(LocalStore.new(raw.block_id, house_dir))
	await _place_from_book("cottage")
	scene._placement._bar.confirmed.emit()
	var built = scene.buildings_state()[0] if scene.buildings_state().size() == 1 else null
	var house: Node3D = scene._buildings.get(1, {}).get("node")
	_check(built is Dictionary and house != null and house.scale.x < 0.1, "Build starts the cottage small")
	var dust: Array = _dust()
	_check(dust.size() == 9, "Build puffs dust at the middle and round the footprint (%d)" % dust.size())
	_check(dust.all(func(d): return d.scale_amount_min >= 0.2 and d.emitting),
		"the puffs are sized for the cottage and emitting")
	if built is Dictionary:
		var rim := Building.rim(scene._walk, Building.at_of(built), Building.base_of(built), int(built.rotation))
		var far := 0.0
		for p: Vector3 in rim:
			var near := INF
			for d: Node3D in dust: near = minf(near, (d.position - Vector3(0, 0.05, 0)).distance_to(p))
			far = maxf(far, near)
		_check(rim.size() == 8 and far < 0.001, "a puff at every rim point")
	await create_timer(0.5).timeout
	_check(is_instance_valid(house) and house.scale.is_equal_approx(Vector3.ONE), "the cottage settles at full size")
	await create_timer(0.8).timeout
	_check(_dust().is_empty(), "the dust is gone")
	scene.queue_free()
	await process_frame
	await _open(LocalStore.new(raw.block_id, house_dir))
	var reopened: Node3D = scene._buildings.get(1, {}).get("node")
	_check(reopened != null and reopened.scale == Vector3.ONE, "reopening shows the cottage at full size")
	_check(_dust().is_empty(), "reopening puffs no dust")
	await create_timer(0.1).timeout
	_check(reopened.scale == Vector3.ONE and _dust().is_empty(), "nothing pops after reopening")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(house_dir): DirAccess.remove_absolute(house_dir.path_join(name))
	DirAccess.remove_absolute(house_dir)

## C-150: the placement bar is Cancel · Rotate · Build; each Rotate turns the preview a quarter about its middle
## (0, 90, 180, 270°, then 0 again) and Build sends place_building with that turn. The cottage stands turned, keeps
## it after reopening, and the player still stops at its walls.
func _placement_turns() -> void:
	var turn_dir := dir + "_turn"
	await _open(LocalStore.new(raw.block_id, turn_dir))
	_check(scene._farming._bar.blueprints == 3, "the Bag end's disc counts the cottage, the well and the coop (SEN-C-776)")
	await _place_from_book("cottage")
	var p = scene._placement
	_check(p._bar.secondary == "Rotate" and p._bar.confirm == "Build" and p._bar.cancel == "Cancel", "the bar: Cancel · Rotate · Build")
	_check(p.type == "cottage" and p.base == Vector2i(3, 3), "the cottage's footprint from the rules")
	_check(_preview_see_through(p), "SEN-C-833 (V-2933): the cottage's preview keeps its flat paint, the whole house at 0.4")
	var start: Vector2i = p.at
	var turns: Array = []
	var still := true
	for i in 4:
		p._bar.secondary_pressed.emit()
		turns.append(p.rotation_steps)
		# C-228: the model turns over 160 ms; the spot is judged at once.
		await create_timer(0.25).timeout
		var facing: Vector3 = p._ghost.transform.basis.z
		still = still and p.at == start and facing.is_equal_approx(Vector3.BACK.rotated(Vector3.UP, p.rotation_steps * PI * 0.5))
	_check(turns == [1, 2, 3, 0] and still, "Rotate turns the preview a quarter in place each press (%s)" % [turns])
	p._bar.secondary_pressed.emit()
	p._bar.secondary_pressed.emit()
	var reason: String = p.reason
	p._bar.confirmed.emit()
	for _i in 3: await process_frame
	var built: Array = scene.buildings_state()
	_check(reason == "" and built.size() == 1 and int(built[0].rotation) == 2 and Building.at_of(built[0]) == start and built[0].type == "cottage",
		"Build places the cottage turned half way round: %s" % [built])
	_check(scene._farming._bar.blueprints == 2 and scene._placement == null and not scene.book_open(),
		"built: back on the farm, not in the book; the disc counts the well and the coop left")
	scene.queue_free()
	await process_frame
	await _open(LocalStore.new(raw.block_id, turn_dir))
	var node: Node3D = scene._buildings.get(1, {}).get("node")
	var middle := Building.center(scene._walk, start, Vector2i(3, 3), 2)
	_check(node != null and node.transform.basis.z.is_equal_approx(Vector3.FORWARD) and node.position.is_equal_approx(middle),
		"reopened, the cottage stands where and as it was turned")
	_check(not scene._walk.clear_position(middle) and not scene._buildings[1].proxies.is_empty(), "its walls still stop the player")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(turn_dir): DirAccess.remove_absolute(turn_dir.path_join(name))
	DirAccess.remove_absolute(turn_dir)

## C-151 (owner SEN-C-137#6, #15): the well and the pail, the whole round in the real scene. A save from before
## watering (a cottage, four carrots sown on dry soil, no grant yet): entering grants the well blueprint and the pail;
## Build Well stands the well (1×1, its ring stops the player); the carrots stay at sowing on dry soil however long;
## Fill at the well draws a pail for 2 Energy; three carrots are watered from it, their soil turns wet and they grow
## from then; the fourth says Pail empty until the pail is filled at the well again.
func _watering_loop() -> void:
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var now: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var seeded := ParcelFarm.empty_state()
	seeded.erase("grants")
	seeded.erase("pail_water")
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1, "wood": 2, "stone": 4}   # SEN-C-776: a well's Timber and Stone
	var water_dir := dir + "_water"
	var store := LocalStore.new(raw.block_id, water_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	DirAccess.make_dir_recursive_absolute(water_dir)
	store._save(seeded, 6)
	var farming := await _open(store)
	_check(farming.last_gains == {"pail": 1} and farming.farm_version == 7, "an older farm gets the pail on entering (the well's blueprint kept from the start)")
	var cells := _free_row(data, farming, 4)
	_check(cells.size() == 4, "four free cells in a row: %s" % [cells])
	if cells.size() != 4: return
	var sown: Dictionary = farming.farm.duplicate(true)
	for at: Vector2i in cells:
		sown.tilled.append(ParcelFarm.key(at))
		sown.crops[ParcelFarm.key(at)] = {"crop": "crop_carrot", "planted_at": now, "ripe_at": ParcelFarm.NEVER, "watered_at": null}
	store._save(sown, 7)
	scene.queue_free()
	await process_frame
	shift[0] += 10 * 60000
	farming = await _open(store)
	_wake_rig()
	_check(farming.last_gains.is_empty(), "the grant comes once")
	_check(farming._crop_art.counts().soil == {"dry": 4, "wet": 0} and farming._crop_art.counts().stages == [0, 4, 0, 0, 0, 0, 0],
		"ten minutes on, the four dry carrots are still at sowing: %s" % [farming._crop_art.counts()])
	_check(farming._bar.blueprints == 1 and scene.book_entries().map(func(e): return e.type) == ["coop", "well"]
		and scene.book_entries()[1].reason == "", "the book offers the coop (short) and the well, the disc counts the well")
	_check(_tip(farming) == "Open your Bag to place your well.", "the card asks for the well: " + _tip(farming))
	await _place_from_book("well")
	var p = scene._placement
	_check(p != null and p.type == "well" and p.base == Vector2i(1, 1) and p._bar.secondary == "Rotate", "the well's placement: 1×1, Rotate as the cottage's")
	_check(_preview_see_through(p), "SEN-C-833 (V-2933): the well's preview keeps its flat paint, every mesh of it (the ring too) at 0.4")
	p._bar.confirmed.emit()
	for _i in 3: await process_frame
	var wells: Array = ParcelFarm.wells(farming.rules, farming.farm)
	_check(wells.size() == 1 and not farming._bar.blueprint_disc().visible and scene.book_entries().all(func(e): return e.reason != ""),
		"the well stands; nothing left to pay for another, no disc on the Bag end")
	if wells.is_empty(): return
	var well: Dictionary = wells[0]
	var built: Dictionary = scene._buildings.get(int(well.id), {})
	var well_cell := Building.at_of(well)
	var middle := Building.center(scene._walk, well_cell, Vector2i.ONE)
	_check(built.get("node") is Node3D and built.node.get_child_count() == 1 and not built.get("proxies", []).is_empty() and not scene._walk.clear_position(middle),
		"the well's model stands and its ring stops the player")
	_check(not cells.any(func(at): return at == well_cell), "the well keeps off the carrots")
	_check(await _key(farming, cells[0]) == ["Water", "Pail empty", UiSceneAction.State.UNAVAILABLE], "an empty pail cannot water")
	var energy: int = farming.energy_value()
	_check(await _key(farming, well_cell) == ["Fill", "2 Energy", UiSceneAction.State.DEFAULT], "at the well: Fill for 2 Energy")
	var seen := await _press(farming, well_cell)
	_check(_beside([well_cell]) and farming.farm.pail_water == 3 and farming.energy_value() == energy - 2 and "−2 Energy" in _floats(farming),
		"Fill: beside the well, a full pail of 3, 2 Energy")
	_check(seen.clips.has("pail/draw") and seen.pail, "Fill plays C-153's draw with the pail in hand")
	_check(seen.speed < HAND_SPEED_MAX and seen.spin < 1.0,
		"C-606: walking up and drawing, no clip cuts in and the figure turns, never snaps round (hand %.2f m/s, turned %.1f° over)" % [seen.speed, seen.spin])
	var settle := Time.get_ticks_msec() + 5000   # the labour clip runs on frame time, the press on the clock
	while scene._labour_left > 0.0 and Time.get_ticks_msec() < settle: await process_frame
	await process_frame
	var hand: Node3D = scene._rig.get_node_or_null("BucketGesture")
	_check(hand != null and hand.visible and scene._carrying and scene._clip == "pail/carry"
		and (hand.get_node("Hand") as BoneAttachment3D).get_skeleton() == scene._rig.skeleton,
		"C-606: the pail hangs from the rig's right wrist and stays in hand once filled, the player in its carry pose (%s)" % scene._clip)
	var player := scene._rig.get_node("AnimationPlayer") as AnimationPlayer
	var resolved := true
	for motion in ["pail/draw", "pail/pour"]:
		var anim := player.get_animation(motion)
		for t in anim.get_track_count():
			var path := anim.track_get_path(t)
			var node: Node = scene._rig.get_node_or_null(NodePath(path.get_concatenated_names()))
			var sub := String(path.get_concatenated_subnames())
			resolved = resolved and node != null and (sub.is_empty() or (node is Skeleton3D and (node as Skeleton3D).find_bone(sub) >= 0)
				or (not node is Skeleton3D and node.get_indexed(NodePath(sub)) != null))
	_check(resolved, "every track of the pail's draw and pour finds its node on the rig")
	_check(is_equal_approx(scene.labour_seconds("fill", 1.2), 2.22) and is_equal_approx(scene.labour_seconds("water", 1.2), 2.28)
		and is_equal_approx(scene.labour_seconds("till", 1.2), 1.2), "the pail's actions play for their own lengths")
	_check(await _key(farming, well_cell) == ["Fill", "Pail full", UiSceneAction.State.UNAVAILABLE], "a full pail is not filled again")
	# C-644: a Water reply changes nothing the quick bar shows nor what the blueprint count reads; the frame it lands in
	# neither redraws the bar nor counts the blueprints again.
	var bar_slots: Array = farming._bar.slots
	var bar_seeds: Dictionary = farming._bar.seeds_item
	var build_key = scene._build_key
	for i in 3:
		_check(await _key(farming, cells[i]) == ["Water", "", UiSceneAction.State.DEFAULT], "a dry carrot: Water, free (LOCK-02)")
		seen = await _press(farming, cells[i])
		_check(_beside([cells[i]]) and seen.clips.has("pail/pour") and seen.pail and farming.farm.pail_water == 2 - i,
			"watering carrot %d: the pail's pour, the pail at %d" % [i + 1, 2 - i])
		_check(is_same(farming._bar.slots, bar_slots) and is_same(farming._bar.seeds_item, bar_seeds) and build_key != null
			and is_same(scene._build_key, build_key) and farming._bar.blueprints == 0,
			"C-644: carrot %d: the reply leaves the quick bar and the blueprint count as they were" % [i + 1])
		_check(seen.speed < HAND_SPEED_MAX and seen.spin < 1.0 and not seen.clips.has("idle"),
			"C-606: carrot %d: no cut, no snap, the pail kept in hand from the last cell (hand %.2f m/s, turned %.1f° over, %s)"
			% [i + 1, seen.speed, seen.spin, seen.clips.keys()])
		var poured := Time.get_ticks_msec() + 5000
		while scene._labour_left > 0.0 and Time.get_ticks_msec() < poured: await process_frame
		await process_frame
		if i < 2:
			_check(hand.visible and scene._carrying and scene._clip == "pail/carry", "C-606: water left: the pail stays in hand (%s)" % scene._clip)
	await create_timer(scene.PAIL_SHOW_S + 0.2).timeout
	_check(not hand.visible and not scene._carrying and scene._clip == "idle" and (hand.get_node("Hand/Grip") as Node3D).scale == Vector3.ONE,
		"C-606: the Water that empties the pail puts it away, the player idle again (%s)" % scene._clip)
	_check(farming.energy_value() == energy - 2, "watering costs no Energy")
	_check(farming._crop_art.counts().soil == {"dry": 1, "wet": 3}, "three wet cells, one still dry: %s" % [farming._crop_art.counts()])
	_check(await _key(farming, cells[3]) == ["Water", "Pail empty", UiSceneAction.State.UNAVAILABLE], "the fourth: the pail is empty")
	var version: int = farming.farm_version
	await _press(farming, cells[3])
	_check(farming._toast.current_text() == "Pail empty" and farming.farm_version == version, "pressed: Pail empty, nothing sent")
	shift[0] += 13000
	farming._clock_offset_ms += 13000
	await create_timer(farming.get_script().REDRAW_S * 2).timeout
	_check(farming._crop_art.counts().stages == [0, 1, 3, 0, 0, 0, 0], "13 s after watering the three show emergence, the dry one sowing: %s" % [farming._crop_art.counts()])
	await _press(farming, well_cell)
	_check(farming.farm.pail_water == 3, "back at the well the pail fills again")
	await _press(farming, cells[3])
	_check(farming._crop_art.counts().soil == {"dry": 0, "wet": 4} and farming.farm.pail_water == 2, "and the fourth is watered")
	shift[0] += 47000
	farming._clock_offset_ms += 47000
	_check(await _key(farming, cells[0]) == ["Harvest", "", UiSceneAction.State.DEFAULT], "60 s after its watering the first is ripe")
	_check((await _key(farming, cells[3]))[0] == "Growing", "the one watered later is still growing")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(water_dir): DirAccess.remove_absolute(water_dir.path_join(name))
	DirAccess.remove_absolute(water_dir)

## C-152: the chip's top follows the farm level. SEN-C-776 (R23, R24): wells are no level reward any more: at Lv1 the book
## places one well after another while their Timber and Stone last (2 and 4 each, never ×1.25), then its card is a grey Place.
func _level_wells() -> void:
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var now: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.grants = {"watering": now}
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 4, "stone": 8}
	var level_dir := dir + "_levels"
	var store := LocalStore.new(raw.block_id, level_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	DirAccess.make_dir_recursive_absolute(level_dir)
	store._save(seeded, 3)
	var farming := await _open(store)
	var well_card := func() -> Dictionary:
		var found: Array = scene.book_entries().filter(func(e): return e.type == "well")
		return found[0] if not found.is_empty() else {}
	_check(well_card.call().get("reason") == "", "Lv1 without a well: the book places a well")
	await _place_from_book("well")
	scene._placement._bar.confirmed.emit()
	for _i in 3: await process_frame
	_check(ParcelFarm.wells(farming.rules, farming.farm).size() == 1 and farming.farm.bag.wood == 2 and farming.farm.bag.stone == 4
		and well_card.call().get("reason") == "", "Lv1: one well stands, 2 Timber and 4 Stone taken; the card places another (no level limit)")
	await _place_from_book("well")
	scene._placement._bar.confirmed.emit()
	for _i in 3: await process_frame
	_check(ParcelFarm.wells(farming.rules, farming.farm).size() == 2 and well_card.call().get("reason") == "Place" and not await _place_from_book("well"),
		"Lv1: two wells stand; out of Timber and Stone the card is a grey Place and places nothing")
	scene.close_book()
	var saved: Dictionary = store.read()
	saved.farm.level = 3
	store._save(saved.farm, int(saved.farm_version))
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	# The save's 200 (full at Lv1) stays; the top is now Lv3's 230 (SEN-C-754: +15 a level), and the 30 come back with time.
	_check(scene._header.get_node("Energy").value_label.text == "200/230", "Lv3: the chip tops at 230: " + scene._header.get_node("Energy").value_label.text)
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(level_dir): DirAccess.remove_absolute(level_dir.path_join(name))
	DirAccess.remove_absolute(level_dir)

## C-171 (SEN-C-154#139): standing within FEED_REACH_M of the coop's feeder, a tapped cell with a step to do keeps its key:
## the well's Fill (pressed, the pail fills as ever) and a free cell's Till. Untapped, or tapped on a cell with nothing to
## do (the well with a full pail, the coop's floor), the key is Feed, and the press feeds. C-175: from afar, the coop's
## floor tapped offers Feed too, and the press walks up to the feeder first.
func _feeder_yields_to_tapped_cell() -> void:
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var now: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.grants = {"watering": now}
	# SEN-C-776: the coop's and the well's Timber and Stone; Lv2 so the coop gets its hen (R25).
	seeded.bag = {"hoe_starter": 1, "pail": 1, "wood": 10, "stone": 8, "crop_carrot": 2}
	seeded.level = 2
	var feed_dir := dir + "_feeder"
	var store := LocalStore.new(raw.block_id, feed_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	DirAccess.make_dir_recursive_absolute(feed_dir)
	store._save(seeded, 3)
	var farming := await _open(store)
	# C-175#53: the uncleared yard has no room for the coop; its preview starts where the fewest trees, bushes, rocks and
	# weeds stand in the way and says to clear them, instead of "Outside your yard" / "Space taken" under the player.
	scene.begin_placement("coop")
	var place = scene._placement
	_check(place != null and place.type == "coop" and place.reason == Building.CLEAR and place._bar.reason == Building.CLEAR,
		"an uncleared yard: the coop's preview asks to clear the plants and rocks there (%s)" % [place.reason if place != null else "no preview"])
	if place != null:
		var free: Dictionary = scene._cleared()
		_check(Building.reason(scene._data, place.at, place.base, place.rotation_steps, free.taken, farming.protected_path(), free.walk_blocked, "coop") == "",
			"...on a spot the coop fits once they are cleared")
		scene.end_placement()
	# The core's obstacles cleared, so the 7×5 coop finds room; it goes where it fits, then the well from the Build key.
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 4)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	var obstacles: Dictionary = farming.obstacle_cells()
	for turns in 4:
		var at = Building.nearest(scene._data, data.spawn, Vector2i(7, 5), Building.blocked(obstacles, farming.farm), farming.protected_path(),
			scene._walk_blocked(obstacles), turns, "coop")
		if at == null: continue
		await farming.send({"type": "place_building", "building": "coop", "x": at.x, "y": at.y, "rotation": turns})
		break
	for _i in 3: await process_frame
	if await _place_from_book("well"):
		scene._placement._bar.confirmed.emit()
		for _j in 3: await process_frame
	# SEN-C-600: a new coop has one hen; two more as if bought at Scott's, so a second feeding finds a hen free.
	var bought: Dictionary = store._load()
	for b: Dictionary in bought.farm.buildings:
		if b.type == "coop": b.animals = ["hen_white", "hen_brown", "hen_white"]
	store._save(bought.farm, int(bought.version) + 1)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	var wells: Array = ParcelFarm.wells(farming.rules, farming.farm)
	var coops: Array = scene.buildings_state().filter(func(b): return b.type == "coop")
	_check(wells.size() == 1 and coops.size() == 1, "the well and the coop stand: %s" % [scene.buildings_state()])
	if wells.size() != 1 or coops.size() != 1: return
	var well_cell := Building.at_of(wells[0])
	# A clear spot within reach of a feeder (the feeders stand inside the coop, by its open floor).
	var stand = null
	for p: Vector3 in farming.livestock._yards.values()[0].feeder_points:
		for r in [0.5, 0.7, 0.9]:
			for k in 16:
				var q: Vector3 = p + Vector3(r, 0, 0).rotated(Vector3.UP, k * TAU / 16)
				if stand == null and scene._walk.clear_position(q): stand = q
	_check(stand != null, "a clear spot by the feeder")
	if stand == null: return
	var to_feeder := func() -> void:
		scene._walk.position = stand
		scene._actor.position = stand
		farming.picked = null
		await process_frame
		await process_frame
	await to_feeder.call()
	_check(not farming.livestock.feeder_near(scene._actor.position, farming.get_script().FEED_REACH_M).is_empty()
		and [farming._key.verb, farming._key.cost] == ["Feed", "2 Energy"], "by the feeder, nothing tapped: Feed, both carrots at once (SEN-C-775: %s)"
		% [[farming._key.verb, farming._key.cost]])
	_check(await _key(farming, well_cell) == ["Fill", "2 Energy", UiSceneAction.State.DEFAULT], "by the feeder, the well tapped: Fill")
	var energy: int = farming.energy_value()
	await _press(farming, well_cell)
	_check(farming.farm.pail_water == 3 and farming.energy_value() == energy - 2 and farming.farm.bag.crop_carrot == 2,
		"Fill pressed by the feeder fills the pail and feeds nothing")
	await to_feeder.call()
	var free := _free_cell(data, farming)
	_check(not farming.livestock.covers(free) and await _key(farming, free) == ["Till", "2 Energy", UiSceneAction.State.DEFAULT],
		"by the feeder, a free cell tapped: Till")
	await to_feeder.call()
	_check((await _key(farming, well_cell))[0] == "Feed", "by the feeder, the well tapped with a full pail: Feed")
	var floor_cell: Vector2i = scene._walk.cell_at(stand)
	_check(farming.livestock.covers(floor_cell) and (await _key(farming, floor_cell))[0] == "Feed", "by the feeder, the coop's floor tapped: Feed")
	farming.picked = null
	await process_frame
	await process_frame
	energy = farming.energy_value()
	farming._key.pressed_down.emit()
	var deadline := Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	_check(farming.farm.bag.get("crop_carrot", 0) == 0 and farming.energy_value() == energy - 2 and farming.farm.pail_water == 3
		and ParcelFarm.drops_in(farming.farm, int(coops[0].id)).size() == 2, "Feed pressed: two carrots and 2 Energy, two eggs on their way")
	# A carrot more, as if harvested.
	var more: Dictionary = store._load()
	more.farm.bag.crop_carrot = 1
	store._save(more.farm, int(more.version) + 1)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	# C-175: away from the coop, a tap on its floor offers the nearest feeder's Feed; the press walks up to it and feeds.
	var away = null
	for cell: Dictionary in data.cells:
		var q: Vector3 = scene._walk.point(Vector2i(cell.x, cell.y))
		if away == null and q.distance_to(stand) > 4.0 and q.distance_to(stand) < 9.0 and not farming.livestock.covers(Vector2i(cell.x, cell.y)) \
				and scene._walk.clear_position(q) and not scene._paths.route(q, scene._paths.stand_cells([scene._walk.cell_at(stand)])).is_empty():
			away = q
	_check(away != null, "a clear spot away from the coop with a way to its feeder")
	if away != null:
		scene._walk.position = away
		scene._actor.position = away
		farming.picked = null
		await process_frame
		await process_frame
		_check(farming.livestock.feeder_near(away, farming.get_script().FEED_REACH_M).is_empty() and farming._key.verb != "Feed",
			"away from the coop: no Feed of its own")
		_check(await _key(farming, floor_cell) == ["Feed", "1 Energy", UiSceneAction.State.DEFAULT], "away, the coop's floor tapped: Feed")
		energy = farming.energy_value()
		var seen := await _press(farming, floor_cell)
		_check(seen.moved > 2.0 and farming.farm.bag.get("crop_carrot", 0) == 0 and farming.energy_value() == energy - 1,
			"Feed pressed from afar: the player walks up (%.1f m) and feeds" % seen.moved)
		_check(not farming.livestock.feeder_near(scene._walk.position, farming.get_script().FEED_REACH_M + 0.5).is_empty(),
			"the walk ends by a feeder")
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(feed_dir): DirAccess.remove_absolute(feed_dir.path_join(name))
	DirAccess.remove_absolute(feed_dir)

## C-336: `n` spots of barn `building`'s yard (spot indexes, 3 and 4 first; SEN-C-600: as many as its ground holds) whose drop lies beyond the pickup's
## step-away distance (reach × 1.6, ParcelLivestock) from `start`, where an opened scene puts the player, and out of
## reach of wherever the player stands to feed (within 0.9 m of a feeder, the barn's feeder key below). Fewer than `n`
## when not enough fit. On the synthetic fixture parcel (no `-- <farm.json>`) the barn covers the spawn and spot 4 lies 1.14 m
## from it, inside the 1.2 m reach: that milk was picked up as the scene opened, before the player was moved to the
## feeder, so the cold start found one milk. The r4 parcels CI runs keep spots 3 and 4.
func _milk_spots(farming: Node, building: int, start: Vector3, n := 2) -> Array:
	var lv = farming.livestock
	var yard: Dictionary = lv._yards.get(building, {})
	if yard.is_empty(): return []
	var reach: float = float(lv._pickup.reach_m)
	var root: Node3D = yard.root
	var order: Array = [3, 4]
	for i in yard.rule.spots.size():
		if not i in order: order.append(i)
	var out := []
	for i: int in order:
		if i >= yard.rule.spots.size() or out.size() == n: continue
		var at: Vector3 = root.global_transform * lv.Livestock.model_point(yard.rule.spots[i], yard.base, lv._cell_m)
		var ok := Vector2(at.x - start.x, at.z - start.z).length() > reach * 1.6
		for p: Vector3 in yard.feeder_points: ok = ok and Vector2(at.x - p.x, at.z - p.z).length() > reach + 0.9
		if ok: out.append(i)
	return out

## C-192: the barn's feeder key with its reasons shown whole, and milk laid while the app was closed picked up on the
## first walk up to it once the scene is opened again (the cold start of V-594, C-192#61).
func _barn_key_and_cold_milk() -> void:
	var data: Dictionary = scene_data()
	var house_at := _free_block(data)
	var now: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	var cottage := {"model": "cottage", "x": house_at.x, "y": house_at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	# C-231: the cows eat 5 corn.
	# SEN-C-776: the barn's blueprint claimed, its first one's 600 coins, 20 Timber and 10 Stone.
	seeded.bag = {"hoe_starter": 1, "crop_corn": 5, "wood": 20, "stone": 10}
	seeded.blueprints_claimed = {"barn": now}
	seeded.coins = 600
	seeded.level = 3   # SEN-C-776: the barn's blueprint level; the barn gets its cow (Ranching open)
	seeded.grants = {"barn_corn": now}   # C-231's corn for barn owners already noted (a claimed barn blueprint counts)
	var barn_dir := dir + "_barn"
	var store := LocalStore.new(raw.block_id, barn_dir)
	store.now_ms = func() -> int: return int(Time.get_unix_time_from_system() * 1000.0) + shift[0]
	DirAccess.make_dir_recursive_absolute(barn_dir)
	store._save(seeded, 3)
	var farming := await _open(store)
	var cleared := {}
	for anchor: Vector2i in farming._obstacles.values(): cleared[ParcelFarm.key(anchor)] = true
	seeded.cleared = cleared.keys()
	store._save(seeded, 4)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	# Where an opened scene puts the player (the parcel's spawn); every open below starts there.
	var start: Vector3 = scene._walk.position
	var obstacles: Dictionary = farming.obstacle_cells()
	var at = Building.nearest(scene._data, data.spawn, Vector2i(8, 6), Building.blocked(obstacles, farming.farm), farming.protected_path(),
		scene._walk_blocked(obstacles), 0, "barn")
	var placed: Dictionary = await farming.send({"type": "place_building", "building": "barn", "x": at.x, "y": at.y, "rotation": 0}) \
		if at != null else {}
	_check(placed.get("ok", false), "the barn stands (%s)" % [placed.get("code", "no room")])
	if not placed.get("ok", false): return
	var barn: Dictionary = ParcelFarm.buildings_of(farming.farm).filter(func(b): return b.type == "barn")[0]
	# SEN-C-775 (R15): the barn stands empty at farm Lv1; one cow as if bought. Four cows (a Lv1 barn's capacity) fill its trough with
	# 20 milk (R16: 10 hours of 2-hour meals each), laid on four spots away from the start and the feeder.
	var bought: Dictionary = store._load()
	for b: Dictionary in bought.farm.buildings:
		if b.type == "barn": b.animals = ["cow"]
	store._save(bought.farm, int(bought.version) + 1)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	# SEN-C-795: a Lv1 barn holds `capacity` (4); buy.max is a Lv3 one's.
	var cows: int = int(farming.rules.buildings.barn.livestock.capacity)
	var ground: int = ParcelFarm.trough_cap(farming.rules.buildings.barn.livestock, cows)
	var spots := _milk_spots(farming, int(barn.id), start, cows)
	_check(spots.size() == cows and ground == 20, "%d of the barn's spots lie out of reach of the start and the feeder (%s); %d milk fill it"
		% [cows, spots, ground])
	if spots.size() < cows: return
	var to_feeder := func(opened: Node) -> bool:
		var wait := Time.get_ticks_msec() + 30000
		while (opened.busy or not opened.loaded()) and Time.get_ticks_msec() < wait: await process_frame
		if opened.livestock._yards.is_empty(): return false
		var stand = null
		for p: Vector3 in opened.livestock._yards.values()[0].feeder_points:
			for r in [0.5, 0.7, 0.9]:
				for k in 16:
					var q: Vector3 = p + Vector3(r, 0, 0).rotated(Vector3.UP, k * TAU / 16)
					if stand == null and scene._walk.clear_position(q): stand = q
		if stand == null: return false
		scene._walk.position = stand
		scene._actor.position = stand
		opened.picked = null
		await process_frame
		await process_frame
		return true
	_check(await to_feeder.call(farming) and [farming._key.verb, farming._key.cost] == ["Feed", "1 Energy"], "by the barn's feeder: Feed")
	farming._key.pressed_down.emit()
	var deadline := Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	_check(int(farming.farm.bag.get("crop_corn", 0)) == 0 and farming.farm.drops.size() == 1, "Feed takes the five corn for one milk (C-231)")
	_check([farming._key.verb, farming._key.cost, farming._key.state] == ["Feed", "Need 5 more", UiSceneAction.State.UNAVAILABLE]
		and not UiSceneAction.cost_fits("Need 5 more Corn") and UiSceneAction.cost_fits(farming._key.cost),
		"no corn: the key reads `Need 5 more` whole, not a clipped `Need 5 more Corn` (%s)" % farming._key.cost)
	var version: int = farming.farm_version
	farming._key.pressed_down.emit()
	await process_frame
	_check(farming._toast.current_text() == "Need 5 more Corn" and farming.farm_version == version and not farming.busy,
		"its tap toasts the whole `Need 5 more Corn` and sends nothing (%s)" % farming._toast.current_text())
	# The ground full (C-192, SEN-Q-282: two; Q-957: four, one per cow) with corn in the bag. On spots away from the feeder and from
	# where the player starts (_milk_spots), so neither opening the scene nor standing at the feeder picks anything up.
	# Neither given yet, there is nothing to pick up: `Cows are fed`.
	var full: Dictionary = farming.farm.duplicate(true)
	full.bag.crop_corn = 5
	for b: Dictionary in full.buildings:
		if b.type == "barn":
			b.animals = []
			for i in cows: b.animals.append("cow")
	var due: int = int(Time.get_unix_time_from_system() * 1000.0) + shift[0] + 900000
	full.drops = []
	for i in ground: full.drops.append({"id": i + 1, "item": "milk", "amount": 1, "building": int(barn.id), "animal": i % cows,
		"spot": spots[i % cows], "ready_at": due})
	full.drop_seq = ground
	store._save(full, farming.farm_version + 1)
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	_check(await to_feeder.call(farming) and [farming._key.verb, farming._key.cost] == ["Feed", "Cows are fed"]
		and UiSceneAction.cost_fits(farming._key.cost), "every cow's milk on its way: `Cows are fed`, whole (%s)" % farming._key.cost)
	# Both given (the app closed until then): `Pick up milk first` fits as it is.
	scene.queue_free()
	await process_frame
	shift[0] += 960000
	farming = await _open(store)
	_check(await to_feeder.call(farming) and [farming._key.verb, farming._key.cost] == ["Feed", "Pick up milk first"]
		and UiSceneAction.cost_fits(farming._key.cost), "a full ground of milk: `Pick up milk first`, whole (%s)" % farming._key.cost)
	_check(farming.farm.drops.size() == ground and farming._picking.is_empty(), "standing at the feeder picks none up (%s on the way)"
		% [farming._picking])
	farming._key.pressed_down.emit()
	await process_frame
	_check(farming._toast.current_text() == "Pick up milk first", "its tap toasts it")
	# Opened cold again with the milk laid: the first walk up to a milk picks it up.
	scene.queue_free()
	await process_frame
	farming = await _open(store)
	deadline = Time.get_ticks_msec() + 30000
	while (farming.busy or not farming.loaded()) and Time.get_ticks_msec() < deadline: await process_frame
	var lv = farming.livestock
	var laid: Array = lv.snapshot().values()[0].drops
	_check(laid.size() == ground, "after a cold start every milk lies on the ground (%s)" % [laid])
	var id: int = laid[0] if not laid.is_empty() else -1
	var milk = lv.drop_position(id)
	var stand = null
	if milk is Vector3:
		for r in [0.4, 0.5, 0.6]:
			for k in 16:
				var q: Vector3 = milk + Vector3(r, 0, 0).rotated(Vector3.UP, k * TAU / 16)
				if stand == null and scene._walk.clear_position(q): stand = q
	_check(stand != null, "a clear spot within reach of the milk")
	if stand == null: return
	scene._walk.position = stand
	scene._actor.position = stand
	deadline = Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline and (farming.busy or farming.farm.drops.any(func(d): return int(d.id) == id)):
		await process_frame
	_check(not farming.farm.drops.any(func(d): return int(d.id) == id) and int(farming.farm.bag.get("milk", 0)) >= 1,
		"walking up to it once picks it up (bag milk %d)" % int(farming.farm.bag.get("milk", 0)))
	scene.queue_free()
	await process_frame
	for name in DirAccess.get_files_at(barn_dir): DirAccess.remove_absolute(barn_dir.path_join(name))
	DirAccess.remove_absolute(barn_dir)

## `n` free core cells side by side along x, or [].
func _free_row(data: Dictionary, farming: Node, n: int) -> Array:
	var house := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	var free := func(at: Vector2i) -> bool:
		return data.by_cell.has(at) and data.by_cell[at].zone == "core" and not farming._path.has(at) and not obstacles.has(at) \
			and not house.has(at) and not Space.door_row(farming.farm).has(at) and (at - data.spawn).length() > 3 \
			and Space.in_land(farming._data, at)
	for cell: Dictionary in data.cells:
		var row: Array = []
		for dx in n: row.append(Vector2i(cell.x + dx, cell.y))
		if row.all(free): return row
	return []

func _older_dataset_claim() -> void:
	var server := OldClaimServer.new()
	server.block_id = raw.block_id
	server.dataset = "sf-dynamic-farm-older"
	var bag := {"hoe_starter": 1, "seed_carrot": 2, "blueprint_cottage": 1, "blueprint_coop": 1}
	server.farm = ParcelFarm.empty_state()
	server.farm.bag = bag; server.farm.welcomed_at = 0; server.farm.coins = 12; server.farm.sales = 1
	var client := ApiClient.new("https://fake.invalid/v1", server.handle)
	client.token = "player"
	# Before C-136 nothing named the dataset: the reply is about the claim's older dataset and is refused.
	var old: Dictionary = await RemoteStore.new(client, raw.block_id, raw.dataset_version).read()
	_check(not old.ok and old.code == "OTHER_PARCEL", "a reply on the claim's older dataset is still refused")
	server.drop = 1
	var farming := await _open(RemoteStore.new(client, raw.block_id, raw.dataset_version))
	var deadline := Time.get_ticks_msec() + 30000
	while (farming.busy or not farming.loaded()) and Time.get_ticks_msec() < deadline: await process_frame
	_check(server.enters.size() == 2 and server.enters.all(func(b): return b is Dictionary and b.get("dataset_version") == raw.dataset_version),
		"each enter, the lost one and its retry, names the opened farm's dataset")
	_check(farming.loaded() and not farming.unavailable and not farming._cover.visible, "the moved claim opens: no Could not open your farm")
	_check(farming.farm.get("bag") == bag and farming.farm.get("coins") == 12 and farming.farm.get("house", 0) == null and farming.farm.get("tilled") == [],
		"the moved save shows the kept bag and coins on fresh cells")
	scene.queue_free()
	await process_frame
	# Retry from the cover goes the same way: both tries lost, then the key's Retry opens it.
	server.drop = 2
	server.enters.clear()
	server.dataset = "sf-dynamic-farm-older"
	farming = await _open(RemoteStore.new(client, raw.block_id, raw.dataset_version))
	deadline = Time.get_ticks_msec() + 30000
	while farming.busy and Time.get_ticks_msec() < deadline: await process_frame
	_check(farming.unavailable and farming._cover.visible and farming._cover_label.text == "Could not open your farm.", "two lost tries leave the cover up")
	farming._on_key()
	deadline = Time.get_ticks_msec() + 30000
	while (farming.busy or not farming.loaded()) and Time.get_ticks_msec() < deadline: await process_frame
	_check(server.enters.size() == 3 and server.enters[2].get("dataset_version") == raw.dataset_version and farming.loaded() and not farming.unavailable,
		"Retry names the dataset and opens the moved claim")
	scene.queue_free()
	await process_frame

## C-113: the scene's own server store (the one the map's "Enter my farm" gets) names the release of the farm file it
## opened, not the map's: an r6 home's r6 farm names r6, so the server leaves it on r6 (Q-172); an r4 home opens in r8
## and names r8, so the server moves it (Q-168).
func _release_named_on_enter() -> void:
	var net = root.get_node_or_null("Net")
	if net == null:
		_check(false, "Net autoload is present"); return
	var was_client = net.client
	var was_local = ProjectSettings.get_setting("sensen/dynamic_farm/local_farm_save", false)
	ProjectSettings.set_setting("sensen/dynamic_farm/local_farm_save", false)
	for case in [["sf-dynamic-farm-20261124-r6", "sf-dynamic-farm-20261124-r6", "an r6 home opened in its r6 farm names r6 and stays on r6"],
			["sf-dynamic-farm-20261118-r4", "sf-dynamic-farm-20261125-r8", "an r4 home opened in r8 names r8 and moves to r8"]]:
		var server := OldClaimServer.new()
		server.block_id = raw.block_id
		server.dataset = case[0]
		server.farm = ParcelFarm.empty_state()
		server.farm.bag = {"hoe_starter": 1}; server.farm.welcomed_at = 0
		net.client = ApiClient.new("https://fake.invalid/v1", server.handle)
		net.client.token = "player"
		var farm := raw.duplicate(true)
		farm.dataset_version = case[1]
		var farming := await _open(null, farm, true)
		var deadline := Time.get_ticks_msec() + 30000
		while (farming.busy or not farming.loaded()) and Time.get_ticks_msec() < deadline: await process_frame
		_check(server.enters.size() == 1 and server.enters[0].get("dataset_version") == case[1] and server.dataset == case[1]
			and farming.loaded() and not farming.unavailable, case[2])
		scene.queue_free()
		await process_frame
	net.client = was_client
	ProjectSettings.set_setting("sensen/dynamic_farm/local_farm_save", was_local)

func _dust() -> Array:
	return scene.get_children().filter(func(n): return n is CPUParticles3D)

func scene_data() -> Dictionary:
	return preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)

## A 3×3 core block away from the path and the arrival, for the stand-in house.
func _free_block(data: Dictionary) -> Vector2i:
	var path := preload("res://modules/dynamic_farm/parcel_space.gd").protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 3:
			for dx in 3:
				var c := at + Vector2i(dx, dy)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

func _free_cell(data: Dictionary, farming: Node, except: Array = []) -> Vector2i:
	var house := ParcelFarm.building_cells(farming.farm)
	var obstacles: Dictionary = farming.obstacle_cells()
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		if cell.zone == "core" and not farming._path.has(at) and not obstacles.has(at) and not house.has(at) and not ParcelFarm.key(at) in farming.farm.tilled \
				and Space.in_land(farming._data, at):   # SEN-C-793: inside the land the farm drew
			var apart := true
			for other: Vector2i in except: apart = apart and (absi(other.x - at.x) > 2 or absi(other.y - at.y) > 2)
			if apart: return at
	return Vector2i(-1, -1)

func _outside_cell(data: Dictionary) -> Vector2i:
	for cell: Dictionary in data.cells:
		if cell.zone == "extension": return Vector2i(cell.x, cell.y)
	return Vector2i(-1, -1)
