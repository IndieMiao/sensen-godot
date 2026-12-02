extends RefCounted
## C-300: a parcel's layout from its farm data alone: the data read, its walk, its scenery plan, its ground and path
## paint, meadow and scenery art, made out of the tree (dynamic_farm.gd puts them in). Run on a worker thread for the
## host (farm_layout_job.gd), started as soon as the parcel's data is read, alongside the loading of the parcel's scene;
## else in the scene's own frame (tests and tools building it directly). The same parcel either way.

const Data = preload("res://modules/dynamic_farm/farm_data.gd")
const Walk = preload("res://modules/dynamic_farm/farm_walk.gd")
const Fieldkit = preload("res://modules/dynamic_farm/parcel_fieldkit.gd")
const GroundPaint = preload("res://modules/dynamic_farm/parcel_ground_paint.gd")
const Ground = preload("res://modules/dynamic_farm/farm_mesh.gd")
const Scenery = preload("res://modules/dynamic_farm/farm_scenery.gd")
const Shade = preload("res://modules/dynamic_farm/farm_shade.gd")

## {data} (data.ok false: unreadable), {data, walk} (no safe arrival point: nothing laid out), else
## {data, walk, plan} with, when the plan is ok, ground, meadow, paint, art, core_art and the worker's marks.
## `delay_ms` holds it that much longer (dynamic_farm.LAYOUT_DELAY_SETTING, a slow device).
static func prepare(farm: Dictionary, slope_gain: float, delay_ms: int) -> Dictionary:
	var data := Data.decode(farm)
	if not data.ok: return {"data": data}
	var walk: RefCounted = Walk.new(data)
	if not walk.clear_position(walk.position): return {"data": data, "walk": walk}
	var laid := lay_out(data, walk, slope_gain, delay_ms)
	laid.data = data
	laid.walk = walk
	return laid

## The parcel's scenery plan, its ground and its path paint, meadow and scenery art: most of the build (about 1.3 s of a
## desktop's main thread, many seconds of an emulator's; on a phone's first entry the art's models are also read and
## recoloured here, C-289 W-1001).
static func lay_out(data: Dictionary, walk: RefCounted, slope_gain: float, delay_ms: int) -> Dictionary:
	if delay_ms > 0: OS.delay_msec(delay_ms)
	var plan := Scenery.plan(data, walk)
	if not plan.ok: return {"plan": plan}
	Shade.enforce_budget(plan, data, walk)
	# The load's stages as dynamic_farm._mark keeps them (no pipeline count off the main thread).
	var marks := [["planned", Time.get_ticks_usec(), null]]
	var laid := {"plan": plan, "ground": Ground.build(data, walk, plan.recipe, true, Shade.can_widen(plan, data, walk), slope_gain),
		"meadow": Fieldkit.meadow(data, walk), "marks": marks}
	# The ground's path paint (a 256² image walked cell by cell: about 0.2 s of a tablet's main thread, C-289).
	laid.paint = GroundPaint.new(data)
	marks.append(["ground_built", Time.get_ticks_usec(), null])
	laid.art = Scenery.build(plan, walk, plan.recipe)
	# Separate batches outside extension occupancy and shadow budgets; stones, bushes
	# and trees still block through the shared model-fitted profiles (Q-16).
	laid.core_art = Scenery.build(plan.core_obstacles, walk, plan.recipe) if laid.art.ok else {"ok": false}
	marks.append(["art_built", Time.get_ticks_usec(), null])
	return laid
