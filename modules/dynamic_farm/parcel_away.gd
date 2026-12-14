extends RefCounted
## SEN-C-829 (final plan SEN-C-748 attachment-8902 §11 R37, owner SEN-Q-1131 point 3): back on the farm after a while away, one
## card first says what the farm made meanwhile (`你不在时：作物 X、蛋 Y、芝士 Z`, “已产满，等你来收”; no red dot, no “idle for
## X hours”). Nothing is collected for the player: everything stays where it was made until it is collected as before.
## - Away: the device keeps, per parcel, the server time the owner was last on that farm (`PATH`, {block_id: ms}; local only,
##   never in the save). The farm marks it while it is open, when it is left or put away and when the app goes to the
##   background. Back on the farm (entering it, or the app coming back to it) at least `min_ms` (the rules' `away.min_minutes`,
##   30) later, the card shows; sooner, or with nothing made, it does not. No mark yet (a first entry on this device): none.
## - What was made: everything that became ready to collect after the mark and is still there, as collecting it would put in the
##   bag (so the card's numbers are what the player gets for it): ripe crops (the crop's yield and the fertilizer's share,
##   ParcelFarm.fertilizer_bonus), fruit ripened on the trees (ParcelFarm.fruits_hanging × the fruit's amount), the bought
##   parcel's line (ParcelPlots.collect's batches), what the animals laid (each drop's amount), the processing buildings' goods
##   done (ParcelProcessing.job_done) and, on the first parcel only (the traps go with the person), the pier's traps ready.
##   Things already ready at the mark are not counted again.

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Plots = preload("res://modules/dynamic_farm/parcel_plots.gd")

const PATH := "user://dynamic_farm_local/away.json"
## Where a farm made from now on keeps its record (ParcelFarming.away_path); tests point it elsewhere.
static var record_path := PATH
## The rules' `away.min_minutes` when absent or out of 1–1440.
const MIN_MINUTES := 30
## The card's rows at most; more items fold the rest into the last row (`Other items`, their sum).
const MAX_ROWS := 6
## The row id standing for the items past MAX_ROWS − 1.
const OTHER := ""
## How often an open farm marks the time (s).
const MARK_S := 30.0
## The groups in the card's order.
const GROUPS := ["crops", "fruit", "line", "animals", "goods", "fish"]

## How long away (ms) the card wants.
static func min_ms(rules: Dictionary) -> int:
	var raw = rules.get("away", {}).get("min_minutes") if rules.get("away") is Dictionary else null
	var minutes := int(raw) if ParcelFarm.whole_in(raw, 1, 1440) else MIN_MINUTES
	return minutes * 60000

## The time marked for `block_id` in the record at `path`, -1 when none.
static func seen(path: String, block_id: String) -> int:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var at = raw.get(block_id) if raw is Dictionary else null
	return int(at) if (at is float or at is int) and float(at) >= 0.0 else -1

## Marks `at` for `block_id`; the other parcels' entries stay as they are.
static func mark(path: String, block_id: String, at: int) -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var all: Dictionary = raw if raw is Dictionary else {}
	all[block_id] = at
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(all))
		file.close()

## What the farm made after `since` and still holds at `now`: [[item, n]] in GROUPS' order (within a group the most first).
## [] when the time away (`now` − `since`) is under min_ms, with no mark (`since` < 0) or when nothing was made.
static func made(rules: Dictionary, farm: Dictionary, since: int, now: int) -> Array:
	if farm.is_empty() or since < 0 or now - since < min_ms(rules): return []
	var groups := {}
	for g: String in GROUPS: groups[g] = {}
	for cell: String in farm.get("crops", {}):
		var crop: Dictionary = farm.crops[cell]
		if ParcelFarm.is_dry(crop) or not _in(int(crop.ripe_at), since, now): continue
		var amount := int(rules.crops[crop.crop]["yield"]) if rules.crops.has(crop.crop) else 1
		_add(groups.crops, str(crop.crop), amount + ParcelFarm.fertilizer_bonus(rules, cell, crop))
	for b: Dictionary in farm.get("buildings", []):
		var fruit = rules.buildings.get(str(b.get("type", "")), {}).get("fruit")
		if fruit is Dictionary:
			var grew := ParcelFarm.fruits_hanging(rules, b, now) - ParcelFarm.fruits_hanging(rules, b, since)
			if grew > 0: _add(groups.fruit, str(fruit.item), grew * int(fruit.amount))
		for job: Dictionary in b.get("jobs", []):
			_add(groups.goods, str(job.recipe), Processing.job_done(job, now) - Processing.job_done(job, since))
	if farm.get("bought") is Dictionary and not (farm.bought as Dictionary).is_empty():
		var line := _line(rules, farm.bought, since, now)
		if not line.is_empty(): _add(groups.line, str(line[0]), int(line[1]))
	for d: Dictionary in farm.get("drops", []):
		if _in(int(d.ready_at), since, now): _add(groups.animals, str(d.item), int(d.amount))
	if not ParcelFarm.bought(farm):
		var traps = Processing.traps_of(farm.get("traps"))
		for i in (traps.size() if traps is Array else 0):
			var slot := Processing.trap_slot(rules, farm, i)
			if not slot.is_empty() and _in(int(slot.ready_at), since, now):
				for fish in slot.fish: _add(groups.fish, str(fish), 1)
	var out: Array = []
	for g: String in GROUPS:
		var items: Array = (groups[g] as Dictionary).keys()
		items.sort_custom(func(a: String, b: String): return groups[g][a] > groups[g][b] or (groups[g][a] == groups[g][b] and a < b))
		for item: String in items: out.append([item, int(groups[g][item])])
	return out

## The card's rows from made(): at most MAX_ROWS, the rest summed into the last ([OTHER, n]).
static func rows(made_: Array) -> Array:
	if made_.size() <= MAX_ROWS: return made_.duplicate(true)
	var out: Array = made_.slice(0, MAX_ROWS - 1).duplicate(true)
	var rest := 0
	for r: Array in made_.slice(MAX_ROWS - 1): rest += int(r[1])
	out.append([OTHER, rest])
	return out

## A bought parcel's line made between `since` and `now`: [item, n] or [] (ParcelPlots.collect's batches and carry).
static func _line(rules: Dictionary, bought: Dictionary, since: int, now: int) -> Array:
	var plots: Dictionary = rules.get("new_plots", {})
	if plots.is_empty() or not plots.lines.has(bought.get("line")): return []
	var v := Plots.value(rules, int(bought.nth), int(bought.cells), str(bought.line))
	if v <= 0: return []
	var before := int(Plots.ready(rules, bought, since).batches)
	var after := int(Plots.ready(rules, bought, now).batches)
	if after <= before: return []
	var p := Plots.price(rules, str(bought.line))
	var carry := int(bought.get("carry", 0)) % p
	var n := 0
	for i in after:
		if i >= before: n += (v + carry) / p
		carry = (v + carry) % p
	return [str(plots.lines[bought.line].item), n] if n > 0 else []

static func _in(at: int, since: int, now: int) -> bool:
	return at > since and at <= now

static func _add(group: Dictionary, item: String, n: int) -> void:
	if n > 0: group[item] = int(group.get(item, 0)) + n
