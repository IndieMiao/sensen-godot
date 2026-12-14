extends SceneTree
## SEN-C-778 (final plan §14 R47 / R48; LOCK-17 / LOCK-19 reconsidered on SEN-Q-1231): the two unmanned stalls in their
## scenes, on the local stand-in for the parcel save. What they sell and how their panels buy is test_parcel_town.gd's;
## this is how one gets there.
## - The farm (dynamic_farm.tscn): the home stall stands at the cottage (a child of its node, inside its 3×3 footprint,
##   clear of the door); near the cottage its button shows, in reach its `Home Stall` strip; a tap on it walks the player
##   to the cottage's front and the stall's panel (ParcelTown HOME_STALL: no greeting) opens over the farm; a purchase
##   there is in the farm's save once the panel is closed; Back closes the panel before anything else of the farm's.
## - The pier (parcel_pier.tscn): the tackle stall stands on the deck by the way in, its footprint off the walk grid (no
##   one walks through it) and off the fishing band; its `Tackle Stall` strip in reach of the arrival; a tap walks there
##   and opens its panel (TACKLE_STALL); a rod bought there is in the pier's save once closed; Back closes it first.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_stalls.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const PIER_SCENE := "res://scenes/dynamic_farm/parcel_pier.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const HomeStall = preload("res://scenes/dynamic_farm/home_stall.gd")
const TackleStall = preload("res://scenes/dynamic_farm/tackle_stall.gd")
const PIER_PARCEL := "p-stall-pier"
var checks := 0
var failures := 0
var dir := "user://test_stalls_%d" % OS.get_process_id()

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void:
		var top: Node = stack.pop_back()
		if top.get_parent(): top.get_parent().remove_child(top)
		top.queue_free()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _wait_for(cond: Callable, secs := 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(secs * 1000.0)
	while not cond.call() and Time.get_ticks_msec() < deadline: await process_frame
	return cond.call()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var router := Router.new()
	RouterFixture.install(root, router)
	await _farm(router)
	await _pier(router)
	for name in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(name))
	DirAccess.remove_absolute(dir)
	print("STALL_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _farm(router: Router) -> void:
	var raw := Fixture.farm()
	var data := preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	var at := _free_block(data)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	var cottage := {"model": "cottage", "x": at.x, "y": at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	seeded.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
	seeded.house = cottage
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1}
	seeded.coins = 100
	seeded.energy = {"value": 100, "at": now, "rested_on": null}
	seeded.grants = {"watering": now}
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	var store := LocalStore.new(raw.block_id, dir)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	router.stack.append(scene)
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 30.0), "own parcel opens")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(await _wait_for(func(): return farming.loaded()), "the save is applied")
	var key: Control = scene._stall_key
	_check(key != null and key.get_parent() == scene._canvas and key.bar.text == "Home Stall", "the home stall's key is on the farm: `Home Stall`")
	var home: Node3D = scene.building_node(1)
	await process_frame
	var prop: Node3D = home.get_node_or_null(HomeStall.PROP) if home != null else null
	_check(prop != null and prop.get_node_or_null("Crate") != null and prop.get_node_or_null("Basket") != null, "the stall stands at the cottage (a crate and a basket)")
	# In the cottage's 3×3 footprint (2.4 m: ±1.2), off the door and its step (x −0.7…0.0) and the sill's dressing.
	var crate := (prop.get_node("Crate") as Node3D).position if prop != null else Vector3.INF
	var half := HomeStall.CRATE_SCALE * Vector2(0.62, 0.44) * 0.5
	const EDGE := 1.2 + 1e-4
	_check(crate.x + half.x <= EDGE and crate.z + half.y <= EDGE and crate.x - half.x >= 0.74 and HomeStall.STALL_BOX.position.x >= 0.74
		and HomeStall.STALL_BOX.end.x <= EDGE and HomeStall.STALL_BOX.end.z <= EDGE, "inside the cottage's footprint, right of the door and the sill (%s)" % crate)
	# Far off: nothing; near: the button; in reach: the strip.
	var far: Vector3 = home.global_transform * Vector3(0.97, 0.0, 12.0)
	scene._walk.position = far
	scene._actor.position = far
	for i in 3: await process_frame
	_check(not key.icon.visible and not key.bar.visible, "12 m off: no button")
	var near: Vector3 = home.global_transform * Vector3(0.97, 0.0, 5.5)
	scene._walk.position = near
	scene._actor.position = near
	scene._focus = home.global_transform * Vector3(0.97, 0.0, 3.0)   # the stall in view
	scene._place_camera()
	for i in 3: await process_frame
	_check(key.icon.visible and not key.bar.visible, "within 8 m: its button")
	var front: Vector3 = home.global_transform * Vector3(0.97, 0.0, 2.0)
	scene._walk.position = front
	scene._actor.position = front
	for i in 4: await process_frame
	_check(key.bar.visible and key.bar.text == "Home Stall", "in reach: its strip `Home Stall`")
	var cell = key.stand_cell()
	_check(cell != null and Space.door_row(farming.farm).has(cell), "the player buys from the cottage's front row (%s)" % [cell])
	# A tap on the strip: the player walks up and the panel opens over the farm, with no greeting.
	_check(key.tap(key.bar.hit_rect().get_center()), "a tap on the strip is taken")
	_check(await _wait_for(func(): return scene.stall_open()), "the player walks up and the stall's panel opens")
	for i in 3: await process_frame
	var town: Control = scene._stall
	_check(town != null and town.who == "home_stall" and town.card == null and town.counter != null and town.counter.title == "Home Stall"
		and town.get_parent() == scene._canvas, "its panel: no greeting, `Home Stall`, over the farm")
	_check(town.counter.shelf_ids() == ["seed_carrot", "seed_wheat", "seed_potato", "wood", "stone"], "its shelf: the starter seeds, Timber, Stone")
	_check(not key.icon.visible and not key.bar.visible and not scene._door.bar.visible and not scene.keys_reach_farm(),
		"while it is open: no stall or door key, the keys do not reach the farm")
	var bought: Dictionary = await town.buy("seed_wheat", 3)
	_check(bought.get("ok", false), "three Wheat Seeds bought")
	# Back: the panel first; the farm stays.
	_check(scene.is_back_navigation_locked() and not scene._back_sent, "Back closes the stall's panel, not the farm")
	_check(await _wait_for(func(): return not scene.stall_open()), "… and it is gone")
	_check(await _wait_for(func(): return int(farming.farm.get("bag", {}).get("seed_wheat", 0)) == 3 and int(farming.farm.coins) == 88),
		"the farm reads the save again: 3 Wheat Seeds, 12 coins spent (%s)" % [farming.farm.get("bag")])
	router.stack.erase(scene)
	scene.queue_free()
	for i in 3: await process_frame

## A 3×3 core block away from the path and the arrival, for the cottage (with its front rows free).
func _free_block(data: Dictionary) -> Vector2i:
	var path := Space.protected_path(data)
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 5:
			for dx in 3:
				var c := at + Vector2i(dx, dy - 2)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok and (at - data.spawn).length() > 6: return at
	return Vector2i(-1, -1)

func _pier(router: Router) -> void:
	var store := LocalStore.new(PIER_PARCEL, dir)
	var start := Time.get_ticks_msec()
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	store.now_ms = func() -> int: return t0 + Time.get_ticks_msec() - start
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": {"rod_starter": 1},
		"welcomed_at": t0 - 86400000, "coins": 100, "level": 2, "fishing": {"gifted_at": t0 - 86400000},
		# SEN-C-775 (R40): the Reed Rod at Fishing 11.
		"skills": {"xp": {"fishing": int(ParcelFarm.rules().skills.list.fishing.xp[11])}, "firsts": []}}), 3)
	var pier: Node3D = (load(PIER_SCENE) as PackedScene).instantiate()
	pier.setup({"store": store, "parcel_id": PIER_PARCEL})
	pier.kit_mark_path = dir.path_join("pier_kit_mark.cfg")
	router.stack.append(pier)
	root.add_child(pier)
	_check(await _wait_for(func(): return not (pier.farm.is_empty() or pier.busy), 30.0), "the pier reads the save")
	await process_frame
	var key: Control = pier.tackle_key
	if not ResourceLoader.exists(pier.PIER_SCENE):
		_check(key == null, "the plain stand-in pier has no room for the stall")
		pier.queue_free()
		return
	_check(key != null and key.node != null and key.node.get_parent() == pier.pier and key.bar.text == "Tackle Stall", "the tackle stall stands on the pier: `Tackle Stall`")
	var foot: PackedVector2Array = TackleStall.foot(pier.entrance)
	var inside := foot.size() == 4
	for p: Vector2 in foot:
		inside = inside and Geometry2D.is_point_in_polygon(p, pier.walk_polygon) and not Geometry2D.is_point_in_polygon(p, pier.stand_polygon)
	_check(inside, "its footprint is on the deck, off the fishing band (%s)" % foot)
	var mid: Vector3 = key.node.global_position
	_check(not pier.bp.is_walkable(pier.bp.world_to_cell(mid)), "no one walks through it (its middle is off the walk grid)")
	_check(pier.bp.is_walkable(pier.bp.world_to_cell(key.stand_point())) and pier.bp.is_walkable(pier.bp.world_to_cell(pier.actor.position)),
		"its front and the way in still walk")
	for i in 3: await process_frame
	_check(key.bar.visible or key.icon.visible, "on arrival its button or strip shows")
	_check(key.tap(Vector2.ZERO, pier.cam.project_ray_origin(pier.cam.unproject_position(mid + Vector3(0, 0.6, 0))),
		pier.cam.project_ray_normal(pier.cam.unproject_position(mid + Vector3(0, 0.6, 0)))), "a tap on the stall itself is taken")
	_check(await _wait_for(func(): return pier.stall_open()), "the player walks up and its panel opens")
	for i in 3: await process_frame
	var town: Control = pier.stall
	_check(town != null and town.who == "tackle_stall" and town.card == null and town.counter.title == "Tackle Stall"
		and town.counter.shelf_ids() == ["rod_reed", "rod_carbon", "bait_worm", "bait_lure"], "its panel: no greeting, `Tackle Stall`, rods and baits")
	_check(not pier.keys_reach_pier() and not key.bar.visible, "while it is open the keys do not reach the pier")
	var bought: Dictionary = await town.buy("rod_reed", 1)
	_check(bought.get("ok", false), "a Reed Rod bought")
	_check(pier.is_back_navigation_locked() and not pier._leaving, "Back closes the stall's panel, not the pier")
	_check(await _wait_for(func(): return not pier.stall_open()), "… and it is gone")
	_check(await _wait_for(func(): return int(pier.farm.get("bag", {}).get("rod_reed", 0)) == 1 and int(pier.farm.coins) == 20),
		"the pier reads the save again: the Reed Rod, 80 coins spent")
	router.stack.erase(pier)
	pier.queue_free()
	for i in 3: await process_frame
