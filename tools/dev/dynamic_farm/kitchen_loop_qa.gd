extends "res://tools/dev/dynamic_farm/book_loop_qa.gd"
## Emulator QA entry for the cottage kitchen (C-224): one's own parcel (book_loop_qa.gd: welcomed, its core obstacles
## cleared on first start) with the cottage already standing near the arrival, and what three dishes take — carrots for
## Carrot Cake (Chop Rhythm), Wild Herbs for Herbal Tea (Heat Control), a cabbage and a potato for Cabbage Stew (Add in
## Order) — at 120 Energy so a meal shows what it gives. A recording walks to the cottage's door, goes in, cooks each
## dish, eats one from the bag and walks out. With `sensen/dev/cook_autoplay` (GATHER_QA_COOK_AUTOPLAY) the rounds play
## themselves at that skill (0 sharp … 1 sloppy). The router pushes the cottage over this entry: suspend / resume go to
## the parcel under it. Staged only by gather_qa_apk.sh with GATHER_QA_ENTRY=kitchen; never the main scene of a delivered
## package.
const Space = preload("res://modules/dynamic_farm/parcel_space.gd")
const KITCHEN_BAG := {"hoe_starter": 1, "pail": 1, "crop_carrot": 6, "wild_herb": 6, "crop_cabbage": 2, "crop_potato": 2}

func start_save(farm: Dictionary) -> Dictionary:
	var save := super(farm)
	save.bag = KITCHEN_BAG.duplicate()
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	save.energy = {"value": 120, "at": now, "rested_on": null}
	var data := Data.decode(farm)
	if data.ok:
		var at := _cottage_block(data, save.cleared)
		if at.x >= 0:
			var cottage := {"model": "cottage", "x": at.x, "y": at.y, "width": 3, "depth": 3, "rotation": 0, "built_at": now}
			save.buildings = [cottage.merged({"id": 1, "type": "cottage"})]
			save.house = cottage
	return save

## A 3×3 core block near the arrival, off the protected path, with a free row in front of its door (rotation 0: the door
## faces −y), the nearest such block to the arrival from 4 cells out.
func _cottage_block(data: Dictionary, _cleared: Array) -> Vector2i:
	var path := Space.protected_path(data)
	var best := Vector2i(-1, -1)
	var best_d := INF
	for cell: Dictionary in data.cells:
		var at := Vector2i(cell.x, cell.y)
		var d := Vector2(at - data.spawn).length()
		if d < 4.0 or d >= best_d: continue
		var ok := true
		for dy in range(-2, 3):
			for dx in 3:
				var c := at + Vector2i(dx, dy)
				ok = ok and data.by_cell.has(c) and data.by_cell[c].zone == "core" and not path.has(c)
		if ok:
			best = at
			best_d = d
	return best

func suspend() -> void:
	for c in get_children(): if c.has_method("suspend"): c.suspend()

func resume() -> void:
	for c in get_children(): if c.has_method("resume"): c.resume()
