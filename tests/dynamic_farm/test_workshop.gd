extends SceneTree
## SEN-C-777 on the farm (dynamic_farm.tscn, the local save; C-748 final §8, LOCK-07 / LOCK-11 / LOCK-12 / LOCK-16 reused): a mill
## and a workbench stand. Near the mill its button shows (READY with goods done, LOCK-11), in reach its strip `Mill · 3 ready`;
## a tap walks the player up to it and opens its panel: the queue card (`Collect 3`, `Again`, `Fill`) and a row per recipe
## (`Make`, a level gate, `Make Wheat Flour first`); Collect brings the flour into the bag (on its Goods page), Make queues one
## more. The workbench's panel lists its tools; Craft makes the scythe. Scott's Kitchen Upgrades has the processing queue's card,
## his Animals the auto feeder's (ParcelTown), each with its gate on the key.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_workshop.gd
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
const BagPages = preload("res://modules/dynamic_farm/parcel_bag_pages.gd")
const MIN := 60000
const HOUR_MS := 3600000
var checks := 0
var failures := 0
## Loaded at run time (they need the autoloads' classes).
var WorkshopPanel: GDScript
var UpgradeCard: GDScript

class Router extends Node:
	var stack: Array = []
	var farm: Node
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else farm
	func push_instance(_path: String, _args := {}) -> Node: return null
	func pop_instance() -> void: pass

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

func _xp(skill: String, level: int) -> float:
	return 0.0 if level <= 1 else float(ParcelFarm.rules().skills.list[skill].xp[level - 2])

func _run() -> void:
	WorkshopPanel = load("res://scenes/dynamic_farm/workshop_panel.gd")
	UpgradeCard = load("res://scenes/dynamic_farm/farm_upgrade_card.gd")
	_model()
	_upgrade_cards()
	await _farm()
	print("WORKSHOP_TESTS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

## The panel's model (pure): the queue's keys, a recipe's gate, “Make X first”, the workbench's tools.
func _model() -> void:
	var rules := ParcelFarm.rules()
	var now := 1795406400000
	var mill := {"id": 2, "type": "mill", "x": 0, "y": 0, "width": 3, "depth": 3, "rotation": 0, "built_at": 0,
		"jobs": [{"recipe": "wheat_flour", "count": 5, "seconds": 180, "start_at": now - 10 * MIN, "items": {"crop_wheat": 3}}]}
	var oven := {"id": 3, "type": "oven", "x": 4, "y": 0, "width": 3, "depth": 3, "rotation": 0, "built_at": 0}
	var bench := {"id": 4, "type": "workbench", "x": 8, "y": 0, "width": 2, "depth": 2, "rotation": 0, "built_at": 0}
	var farm := {"level": 5, "buildings": [mill, oven, bench], "bag": {"crop_wheat": 7, "egg": 2, "crop_potato": 3, "stone": 4, "wood": 8},
		"coins": 100, "skills": {"xp": {"cooking": _xp("cooking", 4), "crafting": _xp("crafting", 1)}, "firsts": []}}
	var m: Dictionary = WorkshopPanel.model(rules, farm, 2, now)
	_check(m.name == "Mill" and m.queue.ready == 3 and m.queue.collect == {"type": "collect_goods", "building": 2}
		and m.queue.batches[0].done == 3 and m.queue.batches[0].count == 5, "mill: 3 of 5 done, Collect sends collect_goods")
	_check(m.queue.line == "Queue 5m of 10h", "mill: the queue's line: 5 minutes left of the 10 hours (%s)" % m.queue.line)
	_check(m.queue.again.command == {"type": "process", "building": 2, "recipe": "wheat_flour", "count": 1}
		and m.queue.fill.command == {"type": "process", "building": 2, "recipe": "wheat_flour", "count": 2}, "Again one more, Fill as the wheat allows (2)")
	var rows := {}
	for r: Dictionary in m.rows: rows[r.id] = r
	_check(m.rows.map(func(r): return r.id) == Processing.recipes_at(rules, "mill"), "a row per recipe in the rules' order")
	_check(rows.wheat_flour.label == "Make" and rows.wheat_flour.reason == "" and rows.wheat_flour.facts == "3m · 12 coins",
		"wheat flour: Make, 3m · 12 coins")
	_check(rows.corn_flour.reason == "Make" and rows.corn_flour.command == null, "corn flour without corn: a grey Make (the tile shows it)")
	_check(rows.tofu.reason == "Cooking Lv5 needed", "tofu at Cooking 4: `Cooking Lv5 needed`")
	WorkshopPanel.last_recipe[3] = "wheat_flour"   # another plot's building 3 (ids are a plot's own)
	var ovens: Dictionary = WorkshopPanel.model(rules, farm, 3, now)
	_check(ovens.queue.last == "" and ovens.queue.again.command == null, "a remembered recipe of another building type is not the oven's")
	WorkshopPanel.last_recipe.erase(3)
	var bread: Dictionary = ovens.rows.filter(func(r): return r.id == "bread")[0]
	_check(bread.label == "Make Wheat Flour first" and bread.reason == "" and not bread.primary
		and bread.command == {"type": "process", "building": 2, "recipe": "wheat_flour", "count": 1}, "bread without flour: `Make Wheat Flour first` at the mill")
	var benches: Dictionary = WorkshopPanel.model(rules, farm, 4, now)
	var tools := {}
	for t: Dictionary in benches.tools: tools[t.id] = t
	_check(tools.sickle.command == null and tools.sickle.reason == "Craft" and tools.sickle.label == "Craft",
		"the scythe short of wheat (7 of 10): a grey Craft")
	farm.bag.crop_wheat = 10
	var sickle: Dictionary = WorkshopPanel.model(rules, farm, 4, now).tools.filter(func(t): return t.id == "sickle")[0]
	_check(sickle.command == {"type": "craft", "building": 4, "craft": "sickle", "count": 1} and sickle.reason == "", "with 10 wheat: Craft")
	_check(tools.has("fish_trap") and tools.fish_trap.craft == "fish_trap" and tools.fish_trap.reason == "Crafting Lv2 needed", "the first fish trap waits for Crafting 2")
	_check(tools.has("bait_pea") and benches.rows.map(func(r): return r.id) == ["beeswax_candle"], "pea bait, and the candle as its recipe")
	farm.bag.sickle = 1
	_check(WorkshopPanel.model(rules, farm, 4, now).tools.filter(func(t): return t.id == "sickle")[0].owned, "a scythe made: Owned")

## Scott's two upgrade cards: gates in the server's order, Buy, Built.
func _upgrade_cards() -> void:
	var rules := ParcelFarm.rules()
	var farm := {"level": 9, "bag": {"wood": 20, "stone": 20}, "coins": 3000, "skills": {"xp": {"cooking": _xp("cooking", 11)}, "firsts": []}}
	_check(UpgradeCard.model(rules, farm, "queue").reason == "Farm Lv10 needed", "the queue's card at Lv9: `Farm Lv10 needed`")
	farm.level = 10
	var q: Dictionary = UpgradeCard.model(rules, farm, "queue")
	_check(q.name == "Processing Queue" and q.effect == "Workshops queue 16h" and q.reason == "" and not q.built
		and q.tiles.map(func(t): return [t.id, t.need]) == [["wood", 20], ["stone", 20], ["coins", 3000]], "the queue's card: 16 hours, Buy")
	farm.skills.xp.cooking = _xp("cooking", 10)
	_check(UpgradeCard.model(rules, farm, "queue").reason == "Cooking Lv11 needed", "Cooking 10: `Cooking Lv11 needed`")
	farm.farm_upgrades = {"queue": 1}
	_check(UpgradeCard.model(rules, farm, "queue").built, "bought: Built")
	farm.level = 7
	_check(UpgradeCard.model(rules, farm, "feeder").reason == "Ranching Lv9 needed", "the feeder's card: `Ranching Lv9 needed`")
	var card: Control = UpgradeCard.card(UpgradeCard.model(rules, farm, "feeder"), func(_id): pass)
	_check(card.get_meta(&"key") is UiCommandButton and (card.get_meta(&"key") as UiCommandButton).reason == "Ranching Lv9 needed", "its key says so")
	card.free()

func _farm() -> void:
	var raw := Fixture.farm()
	var data := preload("res://modules/dynamic_farm/farm_data.gd").decode(raw)
	var dir := "user://test_workshop_%d" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var blocks := _free_blocks(data, 2)
	_check(blocks.size() == 2, "two free blocks on the fixture farm")
	if blocks.size() < 2: return
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.buildings = [{"id": 2, "type": "mill", "model": "mill", "x": blocks[0].x, "y": blocks[0].y, "width": 3, "depth": 3, "rotation": 0,
		"built_at": 0, "jobs": [{"recipe": "wheat_flour", "count": 3, "seconds": 180, "start_at": now - 20 * MIN, "items": {"crop_wheat": 3}}]},
		{"id": 4, "type": "workbench", "model": "workbench", "x": blocks[1].x, "y": blocks[1].y, "width": 2, "depth": 2, "rotation": 0, "built_at": 0}]
	seeded.welcomed_at = now - 8 * 86400000
	seeded.bag = {"hoe_starter": 1, "crop_wheat": 16, "stone": 4, "wood": 8}
	seeded.energy = {"value": 100, "at": now, "rested_on": null}
	seeded.grants = {"watering": now}
	seeded.level = 4
	seeded.skills = {"xp": {"cooking": 0.0, "crafting": 0.0}, "firsts": []}
	var file := FileAccess.open(dir.path_join(raw.block_id.validate_filename() + ".json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": raw.block_id, "farm_version": 3, "farm": seeded}))
	file.close()
	var store := LocalStore.new(raw.block_id, dir)
	var router := Router.new()
	RouterFixture.install(root, router)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	router.farm = scene
	var state := {"ready": false}
	scene.preview_ready.connect(func(_s): state.ready = true)
	root.add_child(scene)
	_check(await _wait_for(func(): return state.ready, 30.0), "own parcel opens")
	var farming: Node = scene.get_node("ParcelFarming")
	_check(await _wait_for(func(): return farming.loaded()), "the save is applied")
	var doors: Control = scene._workshops
	_check(doors != null and doors.get_parent() == scene._canvas, "the workshops' buttons are on the farm")
	var mill: Node3D = scene.building_node(2)
	_check(mill != null and scene.building_node(4) != null, "the mill and the workbench stand (stand-in art)")
	var front: Vector3 = mill.global_transform * Vector3(0.0, 0.0, 2.2)
	scene._walk.position = front
	scene._actor.position = front
	for i in 4: await process_frame
	var d: Dictionary = doors.doors.get(2, {})
	_check(not d.is_empty() and d.bar.visible and d.bar.text == "Mill" and d.bar.fact == "3 ready" and d.bar.status == UiStatusBadge.State.READY,
		"in reach the mill's strip: Mill · 3 ready, READY (LOCK-11)")
	_check(doors.tap(d.bar.hit_rect().get_center()), "a tap on the strip is taken")
	_check(await _wait_for(func(): return farming.workshop_open()), "the player walks up and the mill's panel opens")
	var panel = farming.workshop
	_check(panel.title == "Mill" and panel.queue_keys.has("collect") and panel.queue_keys.collect.label == "Collect 3", "the panel: Mill, Collect 3")
	_check(not d.bar.visible and not d.icon.visible, "under the panel the strip goes")
	panel.queue_keys.collect.activated.emit()
	_check(await _wait_for(func(): return int(farming.farm.bag.get("wheat_flour", 0)) == 3), "Collect: three flour into the bag")
	_check(farming.farm.get("skills", {}).get("firsts", []).has("make:wheat_flour"), "Cooking experience for them, the first 10 more")
	_check(await _wait_for(func(): return not farming.workshop.queue_keys.has("collect")), "nothing left to collect")
	farming.workshop.keys.wheat_flour.activated.emit()
	_check(await _wait_for(func(): return ParcelFarm.buildings_of(farming.farm)[0].get("jobs", []).size() == 1 and int(farming.farm.bag.crop_wheat) == 13),
		"Make: one more queued, 3 wheat taken")
	_check(farming.workshop.queue_keys.has("again") and farming.workshop.queue_keys.has("fill"), "Again and Fill for the last recipe")
	farming.workshop.queue_keys.fill.activated.emit()
	_check(await _wait_for(func(): return int(farming.farm.bag.get("crop_wheat", 0)) == 1), "Fill: as many as the wheat allows (4 more)")
	farming.close_workshop()
	_check(not farming.workshop_open(), "✕ closes it")
	# The bag's Goods page holds the flour.
	farming.open_bag("", farming.TAB_ITEMS, "Goods")
	await process_frame
	var goods := BagPages.page_ids(BagPages.categories(ParcelFarm.rules()), farming.bag_ids(), "Goods")
	_check(farming.bag_page == "Goods" and goods == ["wheat_flour"], "the bag's Goods page: the flour (%s)" % [goods])
	farming.close_bag()
	# R20: a sickle harvests the ripe cells nearest the pressed one in the same press (3 with the first), a seed bag sows 3.
	var kept: Dictionary = farming.farm.duplicate(true)
	var c := Vector2i(blocks[0].x + 10, blocks[0].y)
	var ripe := {"crop": "crop_carrot", "planted_at": now - HOUR_MS, "ripe_at": now - 1000, "watered_at": now - HOUR_MS}
	farming.farm.tilled = []
	farming.farm.crops = {}
	for dy in range(-1, 2):
		for dx in range(-1, 2): farming.farm.tilled.append(ParcelFarm.key(c + Vector2i(dx, dy)))
	for at: Vector2i in [c, c + Vector2i.LEFT, c + Vector2i.UP, c + Vector2i(1, 1)]: farming.farm.crops[ParcelFarm.key(at)] = ripe.duplicate()
	var press := {"verb": "harvest", "command": {"type": "harvest", "cell": ParcelFarm.key(c)}}
	_check(farming.tool_extras(c, press).is_empty(), "no sickle: one cell a press")
	farming.farm.bag.sickle = 1
	_check(farming.tool_extras(c, press) == [{"type": "harvest", "cell": ParcelFarm.key(c + Vector2i.UP)}, {"type": "harvest", "cell": ParcelFarm.key(c + Vector2i.LEFT)}],
		"the sickle: the two ripe sides with it (%s)" % [farming.tool_extras(c, press)])
	farming.farm.bag.gold_sickle = 1
	_check(farming.tool_extras(c, press).size() == 3, "the gold sickle: every ripe one around (3 more)")
	farming.farm.crops = {}
	farming.farm.bag.seed_bag = 1
	farming.farm.bag.seed_carrot = 2
	var sow := {"verb": "sow", "command": {"type": "sow", "cell": ParcelFarm.key(c), "crop": "crop_carrot"}}
	_check(farming.tool_extras(c, sow) == [{"type": "sow", "cell": ParcelFarm.key(c + Vector2i.LEFT), "crop": "crop_carrot"}],
		"the seed bag: as many as the seeds go (2 seeds: one more)")
	farming.farm.bag.seed_carrot = 9
	_check(farming.tool_extras(c, sow) == [{"type": "sow", "cell": ParcelFarm.key(c + Vector2i.LEFT), "crop": "crop_carrot"},
		{"type": "sow", "cell": ParcelFarm.key(c + Vector2i.RIGHT), "crop": "crop_carrot"}], "the seed bag: one row of 3, left and right (R20)")
	# Its left not tilled: the row goes right (2 on), never up into an L (SEN-C-777#31).
	farming.farm.tilled.erase(ParcelFarm.key(c + Vector2i.LEFT))
	farming.farm.tilled.append(ParcelFarm.key(c + Vector2i(2, 0)))
	_check(farming.tool_extras(c, sow) == [{"type": "sow", "cell": ParcelFarm.key(c + Vector2i.RIGHT), "crop": "crop_carrot"},
		{"type": "sow", "cell": ParcelFarm.key(c + Vector2i(2, 0)), "crop": "crop_carrot"}],
		"the left not tilled: the row runs right, not up (%s)" % [farming.tool_extras(c, sow)])
	farming.farm.tilled.erase(ParcelFarm.key(c + Vector2i.RIGHT))
	_check(farming.tool_extras(c, sow).is_empty(), "neither side tilled: the tapped cell alone, the one beyond a gap not sown")
	# SEN-C-830 (R20 “一组盖住种地的格子”): the sprinkler waters the dry sown cells of the 3×3 around the pressed one (sides, then
	# corners), never further out, and no more than the pail holds; with the pump the pail is not counted.
	var dry := {"crop": "crop_carrot", "planted_at": now - HOUR_MS, "ripe_at": 9007199254740991, "watered_at": null}
	farming.farm.crops = {}
	for dy in range(-2, 3):
		for dx in range(-2, 3):
			farming.farm.tilled.append(ParcelFarm.key(c + Vector2i(dx, dy)))
			farming.farm.crops[ParcelFarm.key(c + Vector2i(dx, dy))] = dry.duplicate()
	farming.farm.crops[ParcelFarm.key(c + Vector2i.RIGHT)].watered_at = now - 1000
	farming.farm.bag.pail = 1
	farming.farm.pail_water = 12
	var pour := {"verb": "water", "command": {"type": "water", "cell": ParcelFarm.key(c)}}
	_check(farming.tool_extras(c, pour).is_empty(), "no sprinkler: one cell a Water")
	farming.farm.bag.sprinkler = 1
	var wet: Array = farming.tool_extras(c, pour)
	var ring := []
	for at: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN, Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]:
		ring.append({"type": "water", "cell": ParcelFarm.key(c + at)})
	_check(wet == ring, "the sprinkler: the 7 dry ones of the 3×3 with it, not the watered right one nor the ring beyond (%s)" % [wet])
	farming.farm.pail_water = 4
	_check(farming.tool_extras(c, pour).size() == 3, "4 left in the pail: the pressed cell and 3 more")
	farming.farm.bag.water_pump = 1
	farming.farm.pail_water = 0
	_check(farming.tool_extras(c, pour).size() == 7, "the pump: the pail is not counted")
	farming.farm = kept
	# The workbench: Craft the scythe.
	farming.open_workshop(4)
	await process_frame
	_check(farming.workshop_open() and farming.workshop.title == "Workbench" and farming.workshop.keys.has("sickle"), "the workbench's panel lists the scythe")
	_check(farming.workshop.keys.sickle.reason == "Craft", "short of wheat (1 of 10): its key is a grey Craft")
	print("  workshop scene done")
	farming.close_workshop()
	scene.queue_free()
	await process_frame

## `n` separate 3×3 core blocks away from the path and the arrival.
func _free_blocks(data: Dictionary, n: int) -> Array:
	var path := Space.protected_path(data)
	var out: Array = []
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var ok := true
		for dy in 5:
			for dx in 3:
				var c := at + Vector2i(dx, dy - 2)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		for b: Vector2i in out: ok = ok and (absi(at.x - b.x) > 5 or absi(at.y - b.y) > 6)
		if ok and (at - data.spawn).length() > 6: out.append(at)
		if out.size() >= n: break
	return out
