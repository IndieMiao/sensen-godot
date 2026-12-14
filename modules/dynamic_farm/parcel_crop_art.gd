extends Node3D
## Tilled soil and carrots on one's own parcel (C-138). Every tilled cell is its own 1×1 soil block, dry or wet
## (wet is darker, C-134#2 2d); every tilled cell shows one of the carrot's seven stages, named after the owner's
## reference (C-134 attachment-1052, carrot LS-01..07, answer C-134#5 question 3):
##   0 tilled soil (nothing sown) · 1 sowing · 2 emergence · 3 leaf growth · 4 root shoulders · 5 root thickening · 6 maturity
## Stage 0 is the soil block alone. Sowing to root thickening split the time from planting to ripe evenly (one fifth
## each, 12 s of the carrot's 60 s); maturity starts at ripe, exactly when Harvest opens. Stages are derived from the
## save's planted_at / ripe_at only and never saved, so a carrot sown before this change lands in its stage by how
## long it has grown.
## C-151: a carrot grows from when it is watered (`watered_at`, else planted_at for one sown before watering existed);
## one not watered yet stays at sowing on dry soil. Which soil a cell shows (dry or wet) is the caller's.
## C-139: the seven display meshes share one atlas. The library is unpacked only at setup;
## cells still use one MultiMesh per soil state and per occupied plant stage.
## C-141: the plant stages draw with crop_sway.gdshader (the C-140 design, SEN-Q-321): a plant the walking player
## brushes shakes and settles in about a second (shake()), ripe ones sway softly. Each plant layer keeps its draw;
## per plant only a push direction and trigger time ride in the MultiMesh custom data.
## C-208: every layer (collars, a soil state, a plant stage) is cut into CHUNK × CHUNK cell chunks, one MultiMesh each.
## A single MultiMesh for the parcel is culled as a whole, so a field full of carrots drew every plant on or off
## screen; now the chunks off screen are not drawn. On screen the same meshes draw at the same transforms.
## C-231 (0.4.7): wheat, potato, cabbage, corn and pumpkin draw their own six plant stages from C-230's `<crop>_stages.glb`
## (owner SEN-Q-346), on the same soil, with the same stage timing, sway and chunks as the carrot; each crop has its own
## layers (`_crop_stages`), drawn only where it is sown. Their stage names follow each crop (CROPS); stage 0 is still the
## soil alone. A crop the client has no art for shows the soil only.
## C-265: a sync rewrites only the chunks whose cells changed. The scene syncs every 0.25 s; rewriting all 781 cells of a
## full field (soil, collar and plant, a fresh buffer each) stalled the real tablet for up to 200 ms four times a
## second (V-885). A chunk keeps what it last drew (`Layer.drawn`); the same cells in the same order are left alone.
## Cell keys are parsed once, and `next_change_ms` tells the caller when the next plant (any crop) changes stage, so an unchanged
## save need not be synced again before then.
## C-267: carrot_stages.glb is imported with Godot's automatic LODs (simplified index buffers on the same vertices), but
## every chunk (and a wet fade's own block) keeps LOD_BIAS, so the full meshes C-139 confirmed are what draws. On the
## vivo S10 (V-929) neither those LODs nor MSAA 2× / off or hard shadows saved GPU time (all within 0.1 ms of 23 ms a
## frame), so the field keeps drawing as it does (C-267#40); crop_sway_qa.gd's `options` mode still compares them.
## C-309 (0.4.8): the four new crops first grew as the nearest existing crop, tinted (an entry's optional third element,
## on the stage materials' albedo, still honoured). C-346: they now draw their own six stages from C-333's
## `<crop>_stages.glb` (owner SEN-Q-493), through the same layers and sway material as the others, untinted.
## SEN-C-775 (batch 2): the twelve new crops have no art of their own yet; each grows as the nearest existing crop, tinted (C-309's
## way, BATCH_2), until their stage libraries come.

const SOIL_PAINT = preload("res://assets/dynamic_farm/kitchen_garden/tilled.tres")
const GARDEN = preload("res://assets/dynamic_farm/kitchen_garden/carrot_stages.glb")
## C-231: each crop's stage library and its six plant meshes in stage order (sowing .. maturity), C-230's names.
const CROPS := {
	"crop_carrot": [GARDEN, [&"Sowing", &"Emergence", &"LeafGrowth", &"Shoulders", &"Thickening", &"Maturity"]],
	"crop_wheat": [preload("res://assets/dynamic_farm/kitchen_garden/wheat_stages.glb"),
		[&"Sowing", &"Emergence", &"Tillering", &"Elongation", &"Heading", &"Maturity"]],
	"crop_potato": [preload("res://assets/dynamic_farm/kitchen_garden/potato_stages.glb"),
		[&"Planting", &"Emergence", &"Branching", &"Flowering", &"Bulking", &"Maturity"]],
	"crop_cabbage": [preload("res://assets/dynamic_farm/kitchen_garden/cabbage_stages.glb"),
		[&"Sowing", &"Emergence", &"Rosette", &"HeadFormation", &"HeadFirming", &"Maturity"]],
	"crop_corn": [preload("res://assets/dynamic_farm/kitchen_garden/corn_stages.glb"),
		[&"Sowing", &"Emergence", &"StalkGrowth", &"Tasseling", &"GrainFill", &"Maturity"]],
	"crop_pumpkin": [preload("res://assets/dynamic_farm/kitchen_garden/pumpkin_stages.glb"),
		[&"Sowing", &"Emergence", &"VineGrowth", &"Flowering", &"FruitSet", &"Maturity"]],
	# C-346: C-333's stage libraries for the 0.4.8 crops (C-309).
	"crop_pineapple": [preload("res://assets/dynamic_farm/kitchen_garden/pineapple_stages.glb"),
		[&"Sowing", &"Emergence", &"Rosette", &"Flowering", &"FruitSet", &"Maturity"]],
	"crop_sweet_potato": [preload("res://assets/dynamic_farm/kitchen_garden/sweet_potato_stages.glb"),
		[&"Sowing", &"Emergence", &"VineGrowth", &"Flowering", &"Bulking", &"Maturity"]],
	"crop_strawberry": [preload("res://assets/dynamic_farm/kitchen_garden/strawberry_stages.glb"),
		[&"Sowing", &"Emergence", &"LeafGrowth", &"Flowering", &"FruitSet", &"Maturity"]],
	"crop_melon": [preload("res://assets/dynamic_farm/kitchen_garden/melon_stages.glb"),
		[&"Sowing", &"Emergence", &"VineGrowth", &"Flowering", &"FruitSet", &"Maturity"]],
}
## SEN-C-775: new crop → [shared mesh library, original albedo tint kept for material consumers].
const BATCH_2 := {"crop_pea": ["crop_wheat", Color(0.62, 1.0, 0.55)], "crop_lettuce": ["crop_cabbage", Color(0.85, 1.0, 0.7)],
	"crop_beet": ["crop_carrot", Color(0.9, 0.45, 0.6)], "crop_tomato": ["crop_strawberry", Color(1.0, 0.75, 0.7)],
	"crop_soybean": ["crop_wheat", Color(0.8, 0.95, 0.6)], "crop_onion": ["crop_carrot", Color(1.0, 0.95, 0.85)],
	"crop_cotton": ["crop_wheat", Color(1.0, 1.0, 0.95)], "crop_grape": ["crop_melon", Color(0.75, 0.6, 0.95)],
	"crop_chili": ["crop_strawberry", Color(1.0, 0.6, 0.5)], "crop_tea": ["crop_cabbage", Color(0.55, 0.8, 0.5)],
	"crop_sunflower": ["crop_corn", Color(1.0, 0.95, 0.5)], "crop_artichoke": ["crop_cabbage", Color(0.7, 0.85, 0.75)],
	# SEN-C-780 (R41): the golden pumpkin grows as the pumpkin, tinted gold, until its own art.
	"crop_golden_pumpkin": ["crop_pumpkin", Color(1.0, 0.85, 0.35)]}
## The same geometry serves several crops. Pigments belong to the crop, UV islands
## belong to its mesh library. In order: foliage, ripe body, cool return on the body.
const PIGMENTS := {
	"crop_carrot": ["88b748", "fc932d", "df582e"],
	"crop_beet": ["729f4e", "d94970", "973657"],
	"crop_onion": ["77b369", "ffe4a4", "d39b60"],
	"crop_wheat": ["99b043", "ffca48", "da892a"],
	"crop_pea": ["74ae41", "aeda50", "60a340"],
	"crop_soybean": ["87af45", "d9c96b", "a19245"],
	"crop_cotton": ["63995a", "fff3de", "afbfaa"],
	"crop_cabbage": ["7cb554", "cbe880", "83b558"],
	"crop_lettuce": ["9bca42", "dbf582", "a1ca46"],
	"crop_tea": ["42885b", "83b54d", "347659"],
	"crop_artichoke": ["579976", "99c492", "508679"],
	"crop_corn": ["86b248", "ffcc36", "df9027"],
	"crop_sunflower": ["7eaa45", "ffab04", "d87321"],
	"crop_pumpkin": ["7fac47", "ff9831", "d85e30"],
	# SEN-C-780: the golden pumpkin keeps the pumpkin's leaves, a gold body (placeholder until its own art).
	"crop_golden_pumpkin": ["7fac47", "ffd23f", "d9a21f"],
	"crop_potato": ["89b348", "ebbe74", "b77e45"],
	"crop_pineapple": ["4c996f", "ffbe38", "d98026"],
	"crop_sweet_potato": ["7caf4a", "cf6277", "954461"],
	"crop_strawberry": ["86b247", "f94d65", "c33154"],
	"crop_tomato": ["6fa549", "fc6741", "d33929"],
	"crop_chili": ["539450", "ea3032", "b72841"],
	"crop_melon": ["7ba74f", "c5d766", "8da44c"],
	"crop_grape": ["68984a", "9065ed", "6149af"],
}
static var _all := {}

## Every crop drawn: CROPS with its own art, BATCH_2's as their stand-in's library and stages with the tint.
static func entries() -> Dictionary:
	if _all.is_empty():
		_all = CROPS.duplicate()
		for crop: String in BATCH_2:
			var base: Array = CROPS[BATCH_2[crop][0]]
			_all[crop] = [base[0], base[1], BATCH_2[crop][1]]
	return _all
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const STAGES := ["tilled", "sowing", "emergence", "leaf_growth", "root_shoulders", "root_thickening", "maturity"]
const MATURE := 6
const CARROT := "crop_carrot"
const DRY := "dry"
const WET := "wet"
## Matte chips for the tilled surface and its watering transition.
const SOIL_COLORS := {DRY: Color("ae6d3f"), WET: Color("67341f")}
## Mesh names in stage order. Stage zero uses the soil layer, never a second copy.
const PLANTS := [&"Sowing", &"Emergence", &"LeafGrowth", &"Shoulders", &"Thickening", &"Maturity"]
const SWAY_SHADER = preload("res://modules/dynamic_farm/crop_sway.gdshader")
## A shake is over this long after its trigger (the shader's shake_len); its record is dropped then.
const SHAKE_S := 1.2
## Shake timing rides a clock wrapping every SHAKE_WRAP_S, with trigger times on a SHAKE_STEP_S grid (V-652): the
## Compatibility (GLES3) renderer keeps MultiMesh custom data as half floats, truncated, so an unbounded trigger time
## would lose the shake minutes into the scene. Every multiple of 1/32 below 64 is exact in a half float.
const SHAKE_WRAP_S := 64.0
const SHAKE_STEP_S := 1.0 / 32.0

const Kit = preload("res://modules/dynamic_farm/parcel_fieldkit.gd")
## MS-07's grains off freshly tilled soil: the main farm's dust puff (P0Fence.dust, C-114's building dust: its colour,
## size, rise and fall), only fewer grains. Its own copy: preloading the P0 fence here would pull P0's autoload users
## into every parcel script.
const DUST_COLOR := Color(0.86, 0.78, 0.64, 0.75)
## The collar under a cell, dry and wet (instance colours of the one contact batch).
const COLLAR_DRY := Color.WHITE
const COLLAR_WET := Color(0.41, 0.34, 0.27)
## MS-07 water drops: a splash this colour, sized to the cell, gone in half a second.
const DROP_COLOR := Color(0.447, 0.878, 0.969, 0.9)
const DROP_LIFE_S := 0.5
## C-208: a layer's chunk is CHUNK × CHUNK cells. Smaller chunks cull closer to the view's edge but add draws: at the
## game camera 4 draws about 45 % of a 14 × 60 field (one cell chunks 35 %), some 26 chunks a layer.
const CHUNK := 4
## A chunk's box grows by this much (cells): a shaken or swaying plant leans up to about 0.17 of a cell past its own
## box, a popping one overshoots it by about a tenth, so a plant next to the view's edge is never culled early.
const CULL_MARGIN_CELLS := 0.25
## C-267: the chunks' GeometryInstance3D.lod_bias; this large it keeps every mesh at its full detail (LOD 0) at any zoom.
const LOD_BIAS := 1000.0

## One drawn layer cut into chunks (C-208): one MultiMeshInstance3D per chunk of cells, created as cells reach it.
## `material_override` reaches every chunk, `visible` hides the layer.
class Layer extends Node3D:
	var mesh: Mesh
	var custom := false
	var colors := false
	var margin := 0.0
	var material_override: Material:
		set(value):
			material_override = value
			for batch: MultiMeshInstance3D in chunks.values(): batch.material_override = value
	## C-267: every chunk's lod_bias (LOD_BIAS: full detail).
	var lod_bias := LOD_BIAS:
		set(value):
			lod_bias = value
			for batch: MultiMeshInstance3D in chunks.values(): batch.lod_bias = value
	## Chunk -> its MultiMeshInstance3D, in the order they were made.
	var chunks := {}
	## Chunk -> what it draws now (C-265): its cells in instance order, with each collar's soil state after them.
	var drawn := {}

	func _init(layer_mesh: Mesh, custom_data: bool, cull_margin: float) -> void:
		mesh = layer_mesh
		custom = custom_data
		margin = cull_margin

	## The chunk's batch, made on first use. Every chunk keeps the layer's origin, so instance transforms and the
	## shader's MODEL_MATRIX are what one batch had.
	func part(chunk: Vector2i) -> MultiMeshInstance3D:
		if chunks.has(chunk): return chunks[chunk]
		var batch := MultiMeshInstance3D.new()
		batch.name = "Chunk_%d_%d" % [chunk.x, chunk.y]
		# Earth and carrot rows receive the sun; the shared pad supplies contact.
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.extra_cull_margin = margin
		batch.material_override = material_override
		batch.lod_bias = lod_bias
		batch.multimesh = MultiMesh.new()
		batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		batch.multimesh.use_custom_data = custom
		batch.multimesh.use_colors = colors
		batch.multimesh.mesh = mesh
		add_child(batch)
		chunks[chunk] = batch
		return batch

	## Instances drawn over all chunks.
	func count() -> int:
		var total := 0
		for batch: MultiMeshInstance3D in chunks.values(): total += batch.multimesh.instance_count
		return total

var _contact: Layer
var _point: Callable
var _cell_m := 1.0
var _soil := {}     ## DRY / WET -> Layer
## The carrot's plant layers by stage (null at 0); C-231: every crop's in `_crop_stages` (crop -> its array).
var _stages: Array[Layer] = []
var _crop_stages := {}
var _counts := {}
var _crop_counts := {}
## Crop sway (C-141): the clock the shader and the trigger times share, on or off, live shakes (cell -> {push, at}).
var clock := 0.0
var sway := true
var _shakes := {}
## Each plant stage's sway material (index = stage; none for stage 0), the layer's material_override: the carrot's;
## C-231: every crop's in `_crop_materials` (crop -> its array).
var _materials: Array[ShaderMaterial] = []
var _crop_materials := {}
## C-186 MS-07 (C-185 §3.2): cells popping after a reply — cell -> {kind: &"soil" | &"plant", t: seconds}.
var _pops := {}
## Where the last sync drew each cell: cell -> [chunk batch, index, turned, layer] for the soil block, the plant and
## the collar.
var _soil_at := {}
var _plant_at := {}
var _collar_at := {}
## Syncs so far, and chunk batches the last one rewrote (C-265; an unchanged field rewrites none).
var syncs := 0
var rewritten := 0
## When the next plant (any crop) drawn by the last sync changes stage (unix ms), ParcelFarm.NEVER if none will by time alone.
var next_change_ms: int = ParcelFarm.NEVER
## Cell key -> its cell (or null), parsed once: ParcelFarm.parse_key builds a regex per call.
var _cells := {}
## C-211 MS-07: cells just watered, their soil turning from dry to wet — cell -> {t: seconds, node: the cell's own
## soil block, material: its dry → wet material}. The wet batch leaves such a cell out until it is done.
var _wets := {}
var _earth: Mesh
var _dry_material: StandardMaterial3D
var _wet_material: StandardMaterial3D

## `point`: grid cell -> its centre on the ground (FarmWalk.point); `cell_m`: one cell's edge in metres.
func _init(point: Callable, cell_m: float) -> void:
	set_process(false)
	_point = point
	_cell_m = cell_m
	# One opaque collar/clod batch. Instance tint follows the soil state, not a
	# transparent decal hidden under the existing soil mesh.
	_contact = _layer(Kit.mesh("BedFoot"), false, true)
	_contact.material_override = Kit.Art.material()
	var library := GARDEN.instantiate()
	var earth := (library.get_node("Tilled") as MeshInstance3D).mesh
	_soil[DRY] = _layer(earth)
	_soil[WET] = _layer(earth)
	var wet := _soil_paint(WET)
	_earth = earth
	_dry_material = _soil_paint(DRY)
	_soil[DRY].material_override = _dry_material
	_soil[WET].material_override = wet
	_wet_material = wet
	library.free()
	var all := entries()
	for crop: String in all:
		var plants := all[crop][1] as Array
		var tint: Color = all[crop][2] if (all[crop] as Array).size() > 2 else Color.WHITE
		var source := (all[crop][0] as PackedScene).instantiate()
		var layers: Array[Layer] = [null]
		var materials: Array[ShaderMaterial] = [null]
		for plant: StringName in plants:
			var mesh := (source.get_node(NodePath(plant)) as MeshInstance3D).mesh
			var layer := _layer(mesh, true)
			layer.name = "%s_%s" % [crop, plant]
			materials.append(_sway_material(mesh, plant == plants[-1], tint, crop, plant == plants[0]))
			layer.material_override = materials[-1]
			layers.append(layer)
		source.free()
		_crop_stages[crop] = layers
		_crop_materials[crop] = materials
	_stages = _crop_stages[CARROT]
	_materials = _crop_materials[CARROT]
	_counts = {"soil": {DRY: 0, WET: 0}, "stages": []}

## C-288 (G06): the height (m) of a tilled cell's soil block over the ground: the higher of the block and its collar.
func soil_top() -> float:
	return maxf(_earth.get_aabb().end.y, _contact.mesh.get_aabb().end.y) * _cell_m

## Whether `cell` has a soil block drawn (tilled, dry or wet).
func has_soil(cell: Vector2i) -> bool:
	return _soil_at.has(cell)

## Stage 1..6 of a sown carrot at `now_ms` (stage 0 is tilled soil with nothing sown); 1 until it is watered (C-151).
static func stage_of(crop: Dictionary, now_ms: int) -> int:
	if ParcelFarm.is_dry(crop): return 1
	var planted := int(crop.get("watered_at", crop.get("planted_at", 0)))
	var span := int(crop.get("ripe_at", 0)) - planted
	if span <= 0 or now_ms >= planted + span: return MATURE
	var growing := MATURE - 1
	return 1 + clampi((now_ms - planted) * growing / span, 0, growing - 1)

## When a sown crop leaves the stage it is in at `now_ms` (unix ms, the first moment stage_of differs), NEVER once mature
## or while it waits for water (watering changes the save, not the time).
static func next_stage_at(crop: Dictionary, now_ms: int) -> int:
	if ParcelFarm.is_dry(crop): return ParcelFarm.NEVER
	var planted := int(crop.get("watered_at", crop.get("planted_at", 0)))
	var span := int(crop.get("ripe_at", 0)) - planted
	if span <= 0 or now_ms >= planted + span: return ParcelFarm.NEVER
	var growing := MATURE - 1
	var next := clampi((now_ms - planted) * growing / span, 0, growing - 1) + 1
	# The first t with (t - planted) * growing / span >= next (integer division), or ripe for the last step.
	return planted + span if next >= growing else planted + (next * span + growing - 1) / growing

## Whether the client draws `crop` (C-231: the carrot and the five 0.4.7 crops; C-309: the four 0.4.8 stand-ins).
static func drawn(crop: Variant) -> bool:
	return crop is Dictionary and entries().has(str(crop.get("crop", "")))

## `soil`: tilled cell key -> DRY or WET; `crops`: the save's crops (cell key -> {crop, planted_at, ripe_at}).
## Only chunks whose cells changed are rewritten (C-265); a cell's pop, wet fade and shake are put back on its new slot.
func sync(soil: Dictionary, crops: Dictionary, now_ms: int) -> void:
	var blocks := {DRY: [], WET: []}
	var stages: Array = []
	for stage in STAGES.size(): stages.append([])
	var wet_cells := {}
	next_change_ms = ParcelFarm.NEVER
	var by_crop := {}   # crop -> cells per stage
	for crop_id: String in entries():
		by_crop[crop_id] = []
		for stage in STAGES.size(): by_crop[crop_id].append([])
	for key: String in soil:
		if not _cells.has(key): _cells[key] = ParcelFarm.parse_key(key)
		var cell = _cells[key]
		if cell == null: continue
		var wet: bool = soil[key] == WET
		blocks[WET if wet else DRY].append(cell)
		if wet: wet_cells[cell] = true
		var crop = crops.get(key)
		var stage := 0
		if drawn(crop):
			stage = stage_of(crop, now_ms)
			if stage != MATURE: next_change_ms = mini(next_change_ms, next_stage_at(crop, now_ms))
		stages[stage].append(cell)
		if stage > 0: by_crop[str(crop.crop)][stage].append(cell)
	syncs += 1
	rewritten = 0
	for state: String in blocks:
		_fill(_soil[state], blocks[state], false, _soil_at, {})
	var collars := {}
	_fill(_contact, blocks[DRY] + blocks[WET], false, _collar_at, collars, wet_cells)
	for cell: Vector2i in collars: _collar_color(cell, COLLAR_WET if wet_cells.has(cell) else COLLAR_DRY)
	var plants := {}
	for key in _shakes.keys():
		if clock - float(_shakes[key].at) >= SHAKE_S:
			_shakes.erase(key)
			plants[key] = true
	for cell: Vector2i in _wets.keys():
		if not wet_cells.has(cell): _end_wet(cell)
	for cell: Vector2i in _wets: _apply_wet(cell)
	_crop_counts = {}
	for crop_id: String in entries():
		var layers: Array = _crop_stages[crop_id]
		for stage in layers.size():
			if layers[stage] == null: continue
			_fill(layers[stage], by_crop[crop_id][stage], true, _plant_at, plants)
		var sown: Array = by_crop[crop_id].map(func(cells): return cells.size())
		if sown.any(func(n): return n > 0): _crop_counts[crop_id] = sown
	for cell: Vector2i in plants: _write_shake(cell)
	for cell: Vector2i in _pops: _apply_pop(cell)
	_counts = {"soil": {DRY: blocks[DRY].size(), WET: blocks[WET].size()}, "stages": stages.map(func(cells): return cells.size())}

## What the last sync drew: {"soil": {dry, wet}, "stages": [cells per stage 0..6]} (every crop together).
func counts() -> Dictionary:
	return _counts.duplicate(true)

## C-231: the last sync's plants by crop: {crop: [cells per stage 0..6]} for the crops drawn (stage 0 always 0).
func crop_counts() -> Dictionary:
	return _crop_counts.duplicate(true)

## C-231: `crop`'s plant layer at `stage` (1..6), or null.
func stage_layer(crop: String, stage: int) -> Layer:
	var layers: Array = _crop_stages.get(crop, [])
	return layers[stage] if stage >= 0 and stage < layers.size() else null

## Draws `cells` on `layer`, each in its chunk, and records in `where` where: cell -> [chunk batch, index, turned, layer].
## A chunk drawing the same cells as before (and, for the collars, the same soil states) is left as it is (C-265); the
## cells of every chunk rewritten are added to `changed`.
func _fill(layer: Layer, cells: Array, turn: bool, where: Dictionary, changed: Dictionary, wet = null) -> void:
	var by_chunk := {}
	for cell: Vector2i in cells: (by_chunk.get_or_add(chunk_of(cell), []) as Array).append(cell)
	for chunk: Vector2i in layer.chunks:
		if by_chunk.has(chunk) or (layer.drawn.get(chunk, []) as Array).is_empty(): continue
		_forget(layer, chunk, where)
		layer.chunks[chunk].multimesh.instance_count = 0
		layer.chunks[chunk].visible = false
		rewritten += 1
	for chunk: Vector2i in by_chunk:
		var inside: Array = by_chunk[chunk]
		var content := inside.duplicate()
		if wet is Dictionary: content.append_array(inside.map(func(cell): return wet.has(cell)))
		if layer.drawn.get(chunk) == content: continue
		_forget(layer, chunk, where)
		var part := layer.part(chunk)
		if part.multimesh.instance_count != inside.size(): part.multimesh.instance_count = inside.size()
		part.visible = true
		for i in inside.size():
			part.multimesh.set_instance_transform(i, _transform(inside[i], turn, Vector3.ONE))
			where[inside[i]] = [part, i, turn, layer]
			changed[inside[i]] = true
		layer.drawn[chunk] = content
		rewritten += 1

## The chunk's cells are no longer drawn where it drew them (a cell another layer has taken since keeps that).
func _forget(layer: Layer, chunk: Vector2i, where: Dictionary) -> void:
	var part = layer.chunks.get(chunk)
	for cell in layer.drawn.get(chunk, []):
		if cell is Vector2i and where.has(cell) and where[cell][0] == part: where.erase(cell)
	layer.drawn[chunk] = []

## The chunk a cell is drawn in (C-208).
static func chunk_of(cell: Vector2i) -> Vector2i:
	return Vector2i(floori(float(cell.x) / CHUNK), floori(float(cell.y) / CHUNK))

## The instance transform of `cell`, its local scale `s` from its base (soil from the ground, a plant from its root).
func _transform(cell: Vector2i, turn: bool, s: Vector3) -> Transform3D:
	# Plants face one of two ways per cell, keeping seed rows on the soil's ridges.
	var basis := Basis(Vector3.UP, PI) if turn and posmod(cell.x * 7 + cell.y * 11, 2) == 1 else Basis.IDENTITY
	return Transform3D(basis.scaled(s * _cell_m), _point.call(cell))

## MS-07: tilled soil springs up from 0.85 high (160), a sown seedling grows 0 → 1 from its root (200), both back-out.
## Reduced motion: nothing moves (the new state simply shows).
func pop(cell: Vector2i, kind: StringName) -> void:
	if UiMotion.reduced: return
	_pops[cell] = {"kind": kind, "t": 0.0}
	set_process(true)
	_apply_pop(cell)

## MS-07 (C-211): tilled soil puffs `motion/limit/tillDust` grains of dust as it springs up.
## Reduced: no grains.
func dust(cell: Vector2i) -> void:
	if UiMotion.reduced or not is_inside_tree(): return
	var p := CPUParticles3D.new()
	p.name = "TillDust"
	p.one_shot = true
	p.amount = UiTokens.MOTION_LIMIT_TILL_DUST
	p.lifetime = 0.6
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.4
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, -0.6, 0)
	p.scale_amount_min = 0.06
	p.scale_amount_max = 0.12
	p.mesh = _ball(DUST_COLOR)
	p.position = _point.call(cell) + Vector3(0, 0.05, 0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(1.0).timeout.connect(p.queue_free)

## A small unshaded ball for particles. C-644: one per colour, shared by every puff and splash: a new sphere and
## material for each watered cell were built (and uploaded) in the frame its reply lands.
static func _ball(color: Color) -> SphereMesh:
	if _balls.has(color): return _balls[color]
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	_balls[color] = mesh
	return mesh
static var _balls := {}

## MS-07 (C-211): a watered cell's soil turns from dry to wet over `motion/duration/wetFade` (300, standard), and
## `motion/limit/waterDrops` drops splash off it. Reduced (C-678, C-84 §5): the 120 fade to wet, no drops.
func wet_in(cell: Vector2i) -> void:
	if not is_inside_tree() or not _soil_at.has(cell) or _soil_at[cell][3] != _soil[WET]: return
	_end_wet(cell)
	var material := _wet_material.duplicate() as StandardMaterial3D
	var block := _fade_block(_earth, material)
	add_child(block)
	var ms := UiTokens.MOTION_DURATION_FAST_MS if UiMotion.reduced else UiTokens.MOTION_DURATION_WET_FADE_MS
	_wets[cell] = {"t": 0.0, "node": block, "material": material, "ms": float(ms)}
	_apply_wet(cell)
	if not UiMotion.reduced: _splash(cell)
	set_process(true)

## The cells still turning wet (tests).
func wetting() -> Array: return _wets.keys()

## C-632: what a cell's first watering draws that nothing on the parcel has drawn before: its soil block fading to wet
## on its own (one mesh, where the soil's chunks are MultiMeshes) and the drops splashing off it (CPUParticles3D:
## instanced with colours and custom data, unshaded, alpha-blended). Made as wet_in makes them, for PailWarm to draw
## once while one's own parcel loads.
static func water_looks() -> Array[GeometryInstance3D]:
	var library := GARDEN.instantiate()
	var earth := (library.get_node("Tilled") as MeshInstance3D).mesh
	library.free()
	return [_fade_block(earth, _soil_paint(WET)), _drops(1.0)]

## Both batches and the temporary watered block use the same matte finish.
## Only the pigment changes through the existing wetting animation.
static func _soil_paint(state: String) -> StandardMaterial3D:
	var material := SOIL_PAINT.duplicate() as StandardMaterial3D
	material.albedo_color = SOIL_COLORS[state]
	return material

## A watered cell's own soil block for its fade, drawn with `material`.
static func _fade_block(earth: Mesh, material: StandardMaterial3D) -> MeshInstance3D:
	var block := MeshInstance3D.new()
	block.name = "WetFade"
	block.mesh = earth
	block.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	block.lod_bias = LOD_BIAS
	block.material_override = material
	return block

## One splash of drops off a cell `cell_m` wide, not emitting yet.
static func _drops(cell_m: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "WaterDrops"
	p.one_shot = true
	p.amount = UiTokens.MOTION_LIMIT_WATER_DROPS
	p.lifetime = DROP_LIFE_S
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 1.1 * cell_m
	p.initial_velocity_max = 1.5 * cell_m
	p.gravity = Vector3(0, -7.0, 0)
	p.scale_amount_min = 0.05 * cell_m
	p.scale_amount_max = 0.08 * cell_m
	p.mesh = _ball(DROP_COLOR)
	return p

func _splash(cell: Vector2i) -> void:
	var p := _drops(_cell_m)
	p.position = _point.call(cell) + Vector3(0, 0.08 * _cell_m, 0)
	add_child(p)
	p.emitting = true
	get_tree().create_timer(DROP_LIFE_S + 0.5).timeout.connect(p.queue_free)

## Where a cell's wet fade is now: its own block over the cell (the wet batch's instance shrunk out of sight), its
## colour, gloss and collar part way from dry to wet.
func _apply_wet(cell: Vector2i) -> void:
	var w: Dictionary = _wets[cell]
	var k := clampf(float(w.t) * 1000.0 / float(w.ms), 0.0, 1.0)
	var e := 1.0 - pow(1.0 - k, 3.0)   # cubic out (the `standard` easing)
	(w.node as MeshInstance3D).transform = _transform(cell, false, Vector3.ONE)
	var m: StandardMaterial3D = w.material
	m.albedo_color = _dry_material.albedo_color.lerp(_wet_material.albedo_color, e)
	m.roughness = lerpf(_dry_material.roughness, _wet_material.roughness, e)
	m.metallic_specular = lerpf(_dry_material.metallic_specular, _wet_material.metallic_specular, e)
	var at = _soil_at.get(cell)
	if at != null and int(at[1]) < (at[0] as MultiMeshInstance3D).multimesh.instance_count:
		(at[0] as MultiMeshInstance3D).multimesh.set_instance_transform(int(at[1]), _transform(cell, false, Vector3.ONE * 0.001))
	_collar_color(cell, COLLAR_DRY.lerp(COLLAR_WET, e))

## The fade is over: its block goes and the wet batch draws the cell again.
func _end_wet(cell: Vector2i) -> void:
	if not _wets.has(cell): return
	var w: Dictionary = _wets[cell]
	_wets.erase(cell)
	if is_instance_valid(w.node): (w.node as Node).queue_free()
	var at = _soil_at.get(cell)
	if at != null and int(at[1]) < (at[0] as MultiMeshInstance3D).multimesh.instance_count:
		(at[0] as MultiMeshInstance3D).multimesh.set_instance_transform(int(at[1]), _transform(cell, false, Vector3.ONE))
	if at != null and at[3] == _soil[WET]: _collar_color(cell, COLLAR_WET)

func _collar_color(cell: Vector2i, color: Color) -> void:
	var at = _collar_at.get(cell)
	if at != null and int(at[1]) < (at[0] as MultiMeshInstance3D).multimesh.instance_count:
		(at[0] as MultiMeshInstance3D).multimesh.set_instance_color(int(at[1]), color)

func _process(delta: float) -> void:
	for cell: Vector2i in _pops.keys():
		_pops[cell].t += delta
		_apply_pop(cell)
		var ms := UiTokens.MOTION_DURATION_QUICK_MS if _pops[cell].kind == &"soil" else UiTokens.MOTION_DURATION_BASE_MS
		if float(_pops[cell].t) * 1000.0 >= ms: _pops.erase(cell)
	for cell: Vector2i in _wets.keys():
		_wets[cell].t += delta
		if float(_wets[cell].t) * 1000.0 >= float(_wets[cell].ms): _end_wet(cell)
		else: _apply_wet(cell)
	if _pops.is_empty() and _wets.is_empty(): set_process(false)

func _apply_pop(cell: Vector2i) -> void:
	var p: Dictionary = _pops[cell]
	var soil: bool = p.kind == &"soil"
	var at = (_soil_at if soil else _plant_at).get(cell)
	if at == null: return
	var ms := UiTokens.MOTION_DURATION_QUICK_MS if soil else UiTokens.MOTION_DURATION_BASE_MS
	var k := clampf(float(p.t) * 1000.0 / ms, 0.0, 1.0)
	var c := 1.70158   # back-out (the `pop` easing)
	var e := 1.0 + (c + 1.0) * pow(k - 1.0, 3.0) + c * pow(k - 1.0, 2.0)
	var s := Vector3(1.0, lerpf(0.85, 1.0, e), 1.0) if soil else Vector3.ONE * maxf(0.001, e)
	var layer: MultiMeshInstance3D = at[0]
	if int(at[1]) < layer.multimesh.instance_count: layer.multimesh.set_instance_transform(int(at[1]), _transform(cell, bool(at[2]), s))

func _layer(mesh: Mesh, custom := false, colors := false) -> Layer:
	var layer := Layer.new(mesh, custom, CULL_MARGIN_CELLS * _cell_m)
	layer.colors = colors
	add_child(layer)
	return layer

## Shake the plant drawn on `cell` (C-141): `push` is the world XZ direction away from the player, its length the
## stage's amplitude factor. It starts at the current clock; a plant with nothing drawn there is left alone.
func shake(cell: Vector2i, push: Vector2) -> void:
	if not _plant_at.has(cell): return
	_shakes[cell] = {"push": push, "at": clock}
	_write_shake(cell)

## Advance the sway's clock (s); the shader reads it every frame. Shakes over by now are dropped and their plants
## written still, so a stale trigger time can never come round again on the wrapping shake clock.
func set_clock(seconds: float) -> void:
	clock = seconds
	var wrapped := fposmod(clock, SHAKE_WRAP_S)
	for materials: Array in _crop_materials.values():
		for mat in materials:
			if mat != null:
				mat.set_shader_parameter(&"crop_clock", clock)
				mat.set_shader_parameter(&"shake_clock", wrapped)
	for cell in _shakes.keys():
		if clock - float(_shakes[cell].at) < SHAKE_S: continue
		_shakes.erase(cell)
		_write_shake(cell)

## A trigger time as the shader stores it: on the SHAKE_STEP_S grid (rounded down, so the shake never starts late)
## and wrapped to the shake clock; exact in the half floats GLES3 keeps custom data in.
static func shake_stamp(seconds: float) -> float:
	return fposmod(floorf(seconds / SHAKE_STEP_S) * SHAKE_STEP_S, SHAKE_WRAP_S)

## Sway on or off; off draws the plants still, as before C-141.
func set_sway(on: bool) -> void:
	sway = on
	if not on: _shakes.clear()
	for crop: String in _crop_stages:
		var layers: Array = _crop_stages[crop]
		for stage in layers.size():
			if layers[stage] == null: continue
			(_crop_materials[crop][stage] as ShaderMaterial).set_shader_parameter(&"sway_enabled", on)
			for part: MultiMeshInstance3D in (layers[stage] as Layer).chunks.values():
				for i in part.multimesh.instance_count: part.multimesh.set_instance_custom_data(i, Color(0, 0, 0, 0))

## The live shake of `cell` ({push, at}), else an empty dictionary.
func shake_of(cell: Vector2i) -> Dictionary:
	return _shakes.get(cell, {})

## Whether the stage layer's plants sway as ripe ones (only the last stage); the carrot's unless `crop` names another.
func ripe_layer(stage: int, crop := CARROT) -> bool:
	var materials: Array = _crop_materials.get(crop, [])
	return stage < materials.size() and materials[stage] != null and bool(materials[stage].get_shader_parameter(&"ripe"))

## Every instance is written each sync: resizing a MultiMesh does not promise zeroed custom data.
func _write_shake(cell: Vector2i) -> void:
	var at = _plant_at.get(cell)
	if at != null: (at[0] as MultiMeshInstance3D).multimesh.set_instance_custom_data(int(at[1]), shake_data(cell))

## The custom data `cell`'s plant carries: push direction and stamped trigger time while it shakes, else zero.
func shake_data(cell: Vector2i) -> Color:
	var live = _shakes.get(cell)
	return Color(live.push.x, live.push.y, shake_stamp(live.at), 0.0) if live is Dictionary else Color(0, 0, 0, 0)

## The stage's own copy of the sway material: the painted atlas of the imported material, the mesh's height for the
## bend, and the ripe sway on the mature stage only.
func _sway_material(mesh: Mesh, is_ripe: bool, tint: Color, crop: String, sowing: bool) -> ShaderMaterial:
	var painted := mesh.surface_get_material(0) as StandardMaterial3D
	var mat := ShaderMaterial.new()
	mat.shader = SWAY_SHADER
	if painted != null:
		mat.set_shader_parameter(&"albedo_tex", painted.albedo_texture)
		mat.set_shader_parameter(&"albedo", painted.albedo_color * tint)
		mat.set_shader_parameter(&"roughness", painted.roughness)
	var palette: Array = PIGMENTS.get(crop, PIGMENTS[CARROT])
	mat.set_shader_parameter(&"leaf", Color(palette[0]))
	mat.set_shader_parameter(&"fruit", Color(palette[1]))
	mat.set_shader_parameter(&"fruit_shade", Color(palette[2]))
	mat.set_shader_parameter(&"sowing", sowing)
	var source: String = BATCH_2[crop][0] if BATCH_2.has(crop) else crop
	mat.set_shader_parameter(&"carrot_uv", source == CARROT)
	mat.set_shader_parameter(&"orchard_uv", source in ["crop_melon", "crop_pineapple", "crop_sweet_potato", "crop_strawberry"])
	var box := mesh.get_aabb()
	mat.set_shader_parameter(&"plant_base", box.position.y)
	mat.set_shader_parameter(&"plant_top", box.end.y)
	mat.set_shader_parameter(&"ripe", is_ripe)
	mat.set_shader_parameter(&"shake_wrap", SHAKE_WRAP_S)
	mat.set_shader_parameter(&"shake_len", SHAKE_S)
	mat.set_shader_parameter(&"sway_enabled", sway)
	return mat
