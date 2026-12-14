extends RefCounted
## Where the owner may farm inside their own parcel (Q-39, C-34#14): tilling only on free
## core cells, never under a building (C-150; the refusal still reads "House here"), on the protected path or outside the core.
## C-37: the server now holds the parcel geometry too and refuses the same cells (server/src/parcels/geometry.ts derives
## this protected path cell for cell; tests/dynamic_farm/test_server_geometry.gd holds both to one table).
##
## Schema 4 marks every core cell "no solid decor", so the protected path inside the core
## is derived here: the shortest walk from the entry to the spawn, widened by
## PATH_HALF_WIDTH cells, plus the spawn clearance core obstacles already keep free.
const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Rare = preload("res://modules/dynamic_farm/parcel_rare.gd")
const PATH_HALF_WIDTH := 1
const SPAWN_CLEARANCE := 1
const NEIGHBORS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

## Refusals, in the order they are checked for an empty cell.
const OUTSIDE := "outside"
const PATH := "path"
const HOUSE := "house"
const NO_TOOL := "no_tool"
const NO_SEED := "no_seed"
const NOT_RIPE := "not_ripe"
## SEN-C-628 / SEN-C-629: the door no longer offers Rest (the command is gone; Jasmine's Coffee replaces it), the cells
## along the door say HOUSE as the rest of the cottage.
## The pail (C-151): none in the bag, nothing left in it to water with, or already full at the well.
const NO_PAIL := "no_pail"
const PAIL_EMPTY := "pail_empty"
const PAIL_FULL := "pail_full"
## SEN-C-776 (R29): the parcel's land is used up (tilled cells and buildings); Scott sells more.
const LAND_FULL := "land_full"
## SEN-C-793 (R29): a core cell outside the land's rectangles (the server's OUTSIDE_LAND); Scott's steps reach further.
const OUTSIDE_LAND := "outside_land"
## SEN-C-780: the seed picked is a rare material and Farming is below its crop's level (`need` on the action).
const FARMING_LOW := "farming_low"

## Core cells of the protected path, as {Vector2i: true}.
static func protected_path(data: Dictionary) -> Dictionary:
	var previous := {data.entry: data.entry}
	var queue: Array[Vector2i] = [data.entry]
	var index := 0
	while index < queue.size() and not previous.has(data.spawn):
		var at := queue[index]
		index += 1
		for offset: Vector2i in NEIGHBORS:
			var next := at + offset
			if data.by_cell.has(next) and not previous.has(next):
				previous[next] = at
				queue.append(next)
	var line: Array[Vector2i] = []
	if previous.has(data.spawn):
		var at: Vector2i = data.spawn
		while at != data.entry:
			line.append(at)
			at = previous[at]
		line.append(data.entry)
	var path := {}
	for at in line:
		_mark_core(data, path, at, PATH_HALF_WIDTH)
	_mark_core(data, path, data.spawn, SPAWN_CLEARANCE)
	return path

static func _mark_core(data: Dictionary, into: Dictionary, center: Vector2i, radius: int) -> void:
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var at := center + Vector2i(dx, dy)
			if data.by_cell.has(at) and data.by_cell[at].zone == "core":
				into[at] = true

## Why an empty cell cannot be tilled, or "" when it can (the hoe is checked separately).
## SEN-C-793: `data.land_zone` ({Vector2i: true}, the land's core cells: in_land) set by the owner's farm holds tilling
## inside the land; without it (a preview, a visit) nothing more is checked.
static func till_refusal(data: Dictionary, path: Dictionary, state: Dictionary, cell: Vector2i) -> String:
	if not Data.permits(data, cell, "till"): return OUTSIDE
	if ParcelFarm.building_cells(state).has(cell): return HOUSE
	if not in_land(data, cell): return OUTSIDE_LAND
	if path.has(cell): return PATH
	return ""

## The main key for one cell: {verb, refusal, command, ripe_in_ms}. `command` is {} when the key
## does nothing; `refusal` names why. `obstacles` maps every cell an uncleared core obstacle covers
## to its anchor cell, which names the obstacle in `clear_obstacle` and `cleared` (a tree covers
## a block of cells). Returns {} for a cell off the parcel.
## C-151: a well's cell fills the pail there (only beside the well: the server cannot tell where the player stands);
## a sown, unwatered crop is watered from the pail.
## C-307: a cell with something the yard's refresh brought (the save's `wild`) offers Clear (`clear_wild`).
## C-231: on tilled soil the key sows `seed` (the seed the player picked, the quick bar's Seeds end) while the bag holds
## it, else the first of the rules' crops whose seed the bag holds.
## C-292 / C-302: Flatten is not the main key's: tilled soil offers it as the second action (second_action).
static func action(rules: Dictionary, data: Dictionary, path: Dictionary, obstacles: Dictionary,
		state: Dictionary, cell: Vector2i, now: int, seed := "") -> Dictionary:
	if not data.by_cell.has(cell): return {}
	var well = well_cells(rules, state).get(cell)
	if well != null: return fill_action(rules, state, well)
	# SEN-C-775 (R14): a fruit tree's cells pick it.
	var tree = tree_cells(rules, state).get(cell)
	if tree != null: return pick_action(rules, state, tree, now)
	var key := ParcelFarm.key(cell)
	if obstacles.has(cell):
		var anchor := ParcelFarm.key(obstacles[cell])
		if anchor not in state.cleared:
			return {"verb": "clear", "refusal": "", "command": {"type": "clear_obstacle", "cell": anchor}}
	# C-307: something the yard's refresh brought is cleared with its kind (the server prices it by the kind it has).
	var wild = state.get("wild", {}).get(key)
	if wild is Dictionary:
		return {"verb": "clear", "refusal": "", "command": {"type": "clear_wild", "cell": key, "kind": wild.k}}
	var crop = state.crops.get(key)
	if crop is Dictionary and ParcelFarm.is_dry(crop): return water_action(rules, state, key)
	if crop is Dictionary:
		var left := int(crop.ripe_at) - now
		if left > 0:
			return {"verb": "harvest", "refusal": NOT_RIPE, "command": {}, "ripe_in_ms": left}
		return {"verb": "harvest", "refusal": "", "command": {"type": "harvest", "cell": key}}
	if key in state.tilled:
		var picked := sow_crop(rules, state, seed)
		if not picked.is_empty():
			# SEN-C-780: the gold seed sows the golden pumpkin from its Farming level (server farm.ts sow SKILL_LOW).
			var need := ParcelFarm.sow_need(rules, picked)
			if need > Skills.level(rules, state, "farming"): return {"verb": "sow", "refusal": FARMING_LOW, "need": need, "command": {}}
			return {"verb": "sow", "refusal": "", "command": {"type": "sow", "cell": key, "crop": picked}}
		for crop_id: String in rules.crops:
			# SEN-C-780: a rare material is sown only when picked (the Seeds end), never as the fallback seed.
			if Rare.is_rare(rules, str(rules.crops[crop_id].seed)): continue
			if int(state.bag.get(rules.crops[crop_id].seed, 0)) > 0:
				return {"verb": "sow", "refusal": "", "command": {"type": "sow", "cell": key, "crop": crop_id}}
		return {"verb": "sow", "refusal": NO_SEED, "command": {}}
	var refusal := till_refusal(data, path, state, cell)
	if refusal.is_empty() and int(state.bag.get(rules.till_tool, 0)) <= 0: refusal = NO_TOOL
	# SEN-C-776: the server refuses past the land too (NO_LAND); the parcel's core cells size it.
	if refusal.is_empty() and not ParcelFarm.land_refusal(rules, state, 1, core_cells(data)).is_empty(): refusal = LAND_FULL
	return {"verb": "till", "refusal": refusal,
		"command": {"type": "till", "cell": key} if refusal.is_empty() else {}}

## SEN-C-793: whether `cell` lies in the land's rectangles (`data.land_zone`, set by the owner's farm from ParcelLand.zone_of);
## true when the data has none.
static func in_land(data: Dictionary, cell: Vector2i) -> bool:
	return not data.get("land_zone") is Dictionary or (data.land_zone as Dictionary).has(cell)

## SEN-C-776: the parcel's core cells (its land's cap), -1 when the data has no counts.
static func core_cells(data: Dictionary) -> int:
	return int(data.counts.core) if data.get("counts") is Dictionary and data.counts.has("core") else -1

## C-231: the crop whose seed is `seed`, when the bag holds that seed; else "".
static func sow_crop(rules: Dictionary, state: Dictionary, seed: String) -> String:
	if seed.is_empty() or int(state.get("bag", {}).get(seed, 0)) <= 0: return ""
	for crop_id: String in rules.get("crops", {}):
		if str(rules.crops[crop_id].get("seed", "")) == seed: return crop_id
	return ""

## The cottage's cells along its door (C-148; SEN-C-224: the player walks to its middle to go in). The cottage is the
## first of the save's buildings of type ParcelFarm.HOME_BUILDING (C-150). The model's +Z, the door, turns a quarter per
## rotation step (FarmBuilding.transform): rotation 0 faces −y on the grid, 1 +x, 2 +y, 3 −x. {} without a cottage.
static func door_row(state: Dictionary) -> Dictionary:
	var row := {}
	var home := ParcelFarm.home_building(state)
	if home.is_empty(): return row
	var turn := int(home.rotation) % 4
	var cells := ParcelFarm.building_footprint(home)
	var at := Vector2i(int(home.x), int(home.y))
	var last := at
	for cell: Vector2i in cells: last = Vector2i(maxi(last.x, cell.x), maxi(last.y, cell.y))
	for cell: Vector2i in cells:
		if (turn == 0 and cell.y == at.y) or (turn == 2 and cell.y == last.y) or (turn == 1 and cell.x == last.x) \
				or (turn == 3 and cell.x == at.x):
			row[cell] = true
	return row

## The middle of the door row: where the player walks to go in (they stand just outside it).
static func door_cell(state: Dictionary) -> Variant:
	var row := door_row(state).keys()
	if row.is_empty(): return null
	row.sort()
	return row[row.size() / 2]

## The cells under the wells (C-151), as {Vector2i: the well's building id}.
static func well_cells(rules: Dictionary, state: Dictionary) -> Dictionary:
	var cells := {}
	for well: Dictionary in ParcelFarm.wells(rules, state):
		for at in ParcelFarm.building_footprint(well): cells[at] = int(well.id)
	return cells

## SEN-C-775: the cells under the fruit trees, as {Vector2i: the tree's building id}.
static func tree_cells(rules: Dictionary, state: Dictionary) -> Dictionary:
	var cells := {}
	for b in ParcelFarm.buildings_of(state):
		if b is Dictionary and rules.get("buildings", {}).get(str(b.get("type", "")), {}).has("fruit"):
			for at in ParcelFarm.building_footprint(b): cells[at] = int(b.id)
	return cells

## SEN-C-775 (R14): the key at a fruit tree: Pick takes what hangs ripe (`pick_fruit`, 1 Energy); nothing ripe, it says when
## the next turn ripens it (`ripe_in_ms`).
static func pick_action(rules: Dictionary, state: Dictionary, tree: int, now: int) -> Dictionary:
	var b := {}
	for x in ParcelFarm.buildings_of(state):
		if x is Dictionary and int(x.id) == tree: b = x
	if ParcelFarm.fruits_hanging(rules, b, now) < 1:
		return {"verb": "pick", "refusal": NOT_RIPE, "building": tree, "command": {}, "ripe_in_ms": ParcelFarm.fruit_ready_at(rules, b) - now}
	return {"verb": "pick", "refusal": "", "building": tree, "command": {"type": "pick_fruit", "building": tree}}

## The key at a well: Fill draws a full pail (`draw_water`), refused without a pail or with the pail full (SEN-C-830: or with the
## water pump, whose water needs no pail drawn; the server's PAIL_FULL).
static func fill_action(rules: Dictionary, state: Dictionary, well: int) -> Dictionary:
	var water: Dictionary = rules.watering
	var refusal := NO_PAIL if int(state.bag.get(water.pail, 0)) <= 0 \
		else PAIL_FULL if int(state.get("pail_water", 0)) >= ParcelFarm.pail_uses(rules, state.bag) or ParcelFarm.has_pump(rules, state.bag) \
		else ""
	return {"verb": "fill", "refusal": refusal, "building": well,
		"command": {"type": "draw_water", "building": well} if refusal.is_empty() else {}}

## The key on a sown, unwatered crop: Water uses one from the pail, refused without a pail or with it empty (SEN-C-830: never
## empty with the water pump).
static func water_action(rules: Dictionary, state: Dictionary, key: String) -> Dictionary:
	var refusal := NO_PAIL if int(state.bag.get(rules.watering.pail, 0)) <= 0 \
		else PAIL_EMPTY if int(state.get("pail_water", 0)) <= 0 and not ParcelFarm.has_pump(rules, state.bag) else ""
	return {"verb": "water", "refusal": refusal, "command": {"type": "water", "cell": key} if refusal.is_empty() else {}}

## C-302 (SEN-C-294 R4, owner SEN-Q-462): the second action on `cell` beside the main key (action), {} when it has none.
## Tilled soil, sown or not, offers Flatten (C-292) while the bag holds the hoe; not where the main key has other work
## (the door row, a well, a yard obstacle), nor off the parcel.
## SEN-C-775 (R14; LOCK-02's capsule reused): a sown cell not fertilized yet offers Fertilize instead while Farming is at the
## fertilizer's level and the coins cover it; fertilized (or short of either), Flatten as before.
static func second_action(rules: Dictionary, data: Dictionary, obstacles: Dictionary, state: Dictionary, cell: Vector2i) -> Dictionary:
	if not data.by_cell.has(cell) or door_row(state).has(cell) or well_cells(rules, state).has(cell): return {}
	if obstacles.has(cell) and ParcelFarm.key(obstacles[cell]) not in state.cleared: return {}
	var key := ParcelFarm.key(cell)
	if not (state.crops.get(key) is Dictionary or key in state.tilled): return {}
	var fertilize := fertilize_action(rules, state, key)
	if not fertilize.is_empty(): return fertilize
	if int(state.bag.get(rules.till_tool, 0)) <= 0: return {}
	return flatten_action(rules, state, key)

## SEN-C-775: Fertilize on a sown cell ({} when it cannot be: no crop, fertilized, Farming below the fertilizer's level or
## short of its coins); free of Energy.
static func fertilize_action(rules: Dictionary, state: Dictionary, key: String) -> Dictionary:
	var fz: Dictionary = rules.get("fertilizer", {})
	var crop = state.crops.get(key)
	if fz.is_empty() or not crop is Dictionary or crop.get("fertilized") == true: return {}
	if ParcelFarm.Skills.level(rules, state, "farming") < int(fz.farming) or int(state.get("coins", 0)) < int(fz.coins): return {}
	return {"verb": "fertilize", "refusal": "", "command": {"type": "fertilize", "cell": key}}

## C-292: Flatten on tilled soil (the second action since C-302): free, turns the cell back into plain ground. `crop` names
## the crop on it ("" for none): it goes too, no seed back, so the press asks first and only then sends `crop: true`.
static func flatten_action(rules: Dictionary, state: Dictionary, key: String) -> Dictionary:
	var crop = state.crops.get(key)
	var refusal := NO_TOOL if int(state.bag.get(rules.till_tool, 0)) <= 0 else ""
	return {"verb": "flatten", "refusal": refusal, "crop": str(crop.get("crop", "")) if crop is Dictionary else "",
		"command": {"type": "flatten", "cell": key} if refusal.is_empty() else {}}
