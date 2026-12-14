extends SceneTree
## SEN-C-829 pictures for the design check (C-829#6): the while-away card on the farm in a 360 × 780 phone window drawn × 2.
## Desktop frames by script, not device evidence.
##   godot --path . --resolution 720x1560 --script res://tools/dev/dynamic_farm/c829_away_shots.gd -- <empty dir>
## few: the farm entered two hours after this device's mark, its mill having made 3 Wheat Flour and 1 Corn Flour meanwhile (the
## card as entering shows it). many: the same farm's card for nine items (crops, fruit, eggs, goods, fish): five rows and
## `Other items` with the rest's sum.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Away = preload("res://modules/dynamic_farm/parcel_away.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const MIN := 60000
const HOUR := 3600000

var out := ""

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 1:
		push_error("give <empty dir>")
		quit(2)
		return
	out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	create_timer(300).timeout.connect(func():
		push_error("c829_away_shots timed out")
		quit(1))
	UiMotion.reduced = true
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var data := preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	var dir := out.path_join("save_farm")
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir): DirAccess.remove_absolute(dir.path_join(f))
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var block := _free_block(data)
	var s := ParcelFarm.empty_state()
	s.welcomed_at = now - 8 * 86400000
	s.bag = {"hoe_starter": 1, "pail": 1, "seed_carrot": 3}
	s.level = 4
	s.coins = 300
	s.energy = {"value": 180, "at": now, "rested_on": null}
	s.grants = {"watering": now}
	s.buildings = [{"id": 2, "type": "mill", "model": "mill", "x": block.x, "y": block.y, "width": 3, "depth": 3, "rotation": 0, "built_at": 0,
		"jobs": [{"recipe": "wheat_flour", "count": 3, "seconds": 180, "start_at": now - 40 * MIN, "items": {"crop_wheat": 3}},
			{"recipe": "corn_flour", "count": 1, "seconds": 300, "start_at": now - 20 * MIN, "items": {"crop_corn": 3}}]}]
	var store := LocalStore.new(raw.block_id, dir)
	store._save(s, 3)
	var kept := Away.seen(Away.PATH, raw.block_id)
	Away.mark(Away.PATH, raw.block_id, now - 2 * HOUR)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while farming.away_card == null and Time.get_ticks_msec() < deadline: await process_frame
	await _wait(1.0)
	print("C829_SHOTS few rows: %s" % [farming.away_card.rows.map(func(r): return [r.label, r.value]) if farming.away_card != null else "none"])
	await _shot("C-829-away-few.png")
	farming.close_energy()
	await _wait(0.6)
	farming.show_away_card([["crop_carrot", 12], ["crop_wheat", 9], ["crop_pumpkin", 4], ["fruit_lemon", 6], ["egg", 7], ["milk", 2],
		["wheat_flour", 3], ["cheese", 1], ["fish_carp", 3]])
	await _wait(1.0)
	print("C829_SHOTS many rows: %s" % [farming.away_card.rows.map(func(r): return [r.label, r.value])])
	await _shot("C-829-away-many.png")
	scene.queue_free()
	await _frames(2)
	if kept >= 0: Away.mark(Away.PATH, raw.block_id, kept)
	quit(0)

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
	return Vector2i(4, 4)

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name))

func _frames(n: int) -> void:
	for _i in n: await process_frame

func _wait(secs: float) -> void:
	await create_timer(secs).timeout
	await process_frame
