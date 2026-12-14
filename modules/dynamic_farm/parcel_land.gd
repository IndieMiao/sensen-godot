extends RefCounted
## SEN-C-776 (final plan SEN-C-748 attachment-8902 §10, R29–R31): the land a parcel can use, the client copy of
## server/src/parcels/land.ts. Tilled cells and building footprints use it; it starts at the rules' `land.start` (120) and
## grows by a step a farm level from Lv2 to Lv8, bought at Scott's (`expand_land`). A parcel's cap is its core cells ×
## `core_ratio` (0.42), rounded to `round_to` (10), within `min`–`max` (240–600); `steps` are the median parcel's (cap 300)
## and scale by (cap − start) ÷ their cells for another size: cells rounded, the last step topping up to the cap, coins and
## materials by the step's own cells (a fixed price per cell). No geometry: `default_core` (717). The save's `land_steps`
## (absent: none) counts the steps bought on this parcel.
## SEN-C-793 (R29 "each step a rectangle outward, at least 6 deep"): the land also has a place on the parcel (zone): a
## rectangle holding `start` usable cells, and per step bought a `depth` (6) deep rectangle against it; tilling and
## buildings stay inside it (the server's OUTSIDE_LAND). Worked out from the parcel and the steps, never saved; the
## rectangles round up, so they hold a few usable cells more than the land count, which still counts as before.

## The rules' `land` read with the server's bounds (land.ts parseLandRules): {} when absent, null when out of them.
static func parse(raw: Variant) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not _whole(raw.get("start"), 1, 8192) or not _whole(raw.get("round_to"), 1, 1000) \
			or not _whole(raw.get("default_core"), 1, 8192) or not (raw.get("core_ratio") is float or raw.get("core_ratio") is int) \
			or not (float(raw.core_ratio) > 0.0 and float(raw.core_ratio) <= 1.0) or not raw.get("steps") is Array or raw.steps.size() > 32:
		return null
	if not _whole(raw.get("depth"), 1, 64): return null
	if not _whole(raw.get("min"), int(raw.start), 8192) or not _whole(raw.get("max"), int(raw.get("min")), 8192): return null
	var steps := []
	var level := 1
	for st in raw.steps:
		if not st is Dictionary or not _whole(st.get("level"), level, 99) or not _whole(st.get("cells"), 1, 8192) \
				or not _whole(st.get("coins"), 0, 1000000) or not st.get("items") is Dictionary:
			return null
		var items := {}
		for item in st.items:
			if not item is String or not _whole(st.items[item], 1, 9999): return null
			items[item] = int(st.items[item])
		level = int(st.level)
		steps.append({"level": level, "cells": int(st.cells), "coins": int(st.coins), "items": items})
	return {"start": int(raw.start), "core_ratio": float(raw.core_ratio), "round_to": int(raw.round_to), "min": int(raw.min),
		"max": int(raw.max), "default_core": int(raw.default_core), "depth": int(raw.depth), "steps": steps}

## A parcel's cap for `core` core cells (R30); `core` < 1 is the rules' default.
static func cap(land: Dictionary, core: int) -> int:
	var n := core if core >= 1 else int(land.default_core)
	var raw := int(floor(float(n) * float(land.core_ratio) / float(land.round_to) + 0.5)) * int(land.round_to)
	return clampi(raw, int(land.min), int(land.max))

## The steps for a parcel of cap `cap_` (R31): [{index, level, cells, coins, items}].
static func offers(land: Dictionary, cap_: int) -> Array:
	var total := 0
	for st: Dictionary in land.steps: total += int(st.cells)
	var extra := maxi(0, cap_ - int(land.start))
	var k := float(extra) / float(total) if total > 0 else 0.0
	var given := 0
	var out := []
	for i in (land.steps as Array).size():
		var st: Dictionary = land.steps[i]
		var last: bool = i == (land.steps as Array).size() - 1
		var cells := maxi(0, extra - given if last else mini(extra - given, _round(float(st.cells) * k)))
		given += cells
		var items := {}
		for item: String in st.items:
			var n := _round(float(st.items[item]) * cells / float(st.cells))
			if n > 0: items[item] = n
		out.append({"index": i, "level": int(st.level), "cells": cells, "coins": _round(float(st.coins) * cells / float(st.cells)),
			"items": items})
	return out

## Steps bought on the parcel (the save's `land_steps`; absent or malformed: 0, as the server's landStepsOf).
static func steps_of(state: Dictionary) -> int:
	var n = state.get("land_steps")
	return int(n) if _whole(n, 1, 32) else 0

## The parcel's land now: start plus the steps bought.
static func area(land: Dictionary, cap_: int, steps: int) -> int:
	var n := int(land.start)
	var all := offers(land, cap_)
	for i in mini(steps, all.size()): n += int(all[i].cells)
	return n

## The next step to buy, {} when all are bought.
static func next_offer(land: Dictionary, cap_: int, steps: int) -> Dictionary:
	var all := offers(land, cap_)
	return all[steps] if steps < all.size() else {}

## SEN-C-793: landZone's targets for a parcel of cap `cap_` with `steps` bought: the start, then each step's cells.
static func targets(land: Dictionary, cap_: int, steps: int) -> Array:
	var out := [int(land.start)]
	var all := offers(land, cap_)
	for i in mini(steps, all.size()): out.append(int(all[i].cells))
	return out

## SEN-C-793 (R29): the land's place on the parcel as rectangles [Rect2i] (position the lowest cell, size in cells), cell
## for cell the server's land.ts landZone (tests/dynamic_farm/fixtures/geometry_cases.json `land` holds both to one table).
## `size` is the grid's, `usable` {Vector2i: true} the cells that can be farmed (core, off the protected path; uncleared
## yard props count), `spawn` the arrival cell; `targets` as targets(). The base: from the usable cell nearest spawn
## (least squared distance, then the lower y, then the lower x), a row or a column at a time: the left and right sides first
## while it is no wider than tall, else the top and bottom; of a pair the side adding more usable cells (even: the side
## nearer the start cell, then +x / +y);
## the other pair when this one adds none and that one does; until it holds targets[0] or every side is off the grid.
## Each step after: a `depth` deep rectangle, `length` long, against a side of one of the zone's rectangles (touching it
## along that side by a cell at least), on the grid and off the zone: the shortest length that holds the step's cells; of
## those the one leaving the zone's bounding box's longer side shortest, then its area smallest (filling a corner), then
## the fewest spare cells, then nearest the middle of
## the side it is against, then +x, +y, −x, −y, then the lower start across, then along. `length` goes up to three times
## ⌈cells ÷ depth⌉. When none holds the cells, the one holding the most (then as above); none at all, no rectangle. The
## cells a step's rectangle holds: the targets so far less the usable cells already in the zone, at least 1.
static func zone(size: Vector2i, usable: Dictionary, spawn: Vector2i, targets_: Array, depth: int) -> Array:
	var W := size.x
	var H := size.y
	var sum := PackedInt32Array()
	sum.resize((W + 1) * (H + 1))
	var anchor := Vector2i(-1, -1)
	var near := -1
	for y in H:
		for x in W:
			var on := 1 if usable.has(Vector2i(x, y)) else 0
			sum[(y + 1) * (W + 1) + x + 1] = on + sum[y * (W + 1) + x + 1] + sum[(y + 1) * (W + 1) + x] - sum[y * (W + 1) + x]
			if on == 1:
				var d := (x - spawn.x) * (x - spawn.x) + (y - spawn.y) * (y - spawn.y)
				if near < 0 or d < near:
					near = d
					anchor = Vector2i(x, y)
	if near < 0 or targets_.is_empty(): return []
	var count := func(x0: int, y0: int, x1: int, y1: int) -> int:
		x0 = maxi(0, x0)
		y0 = maxi(0, y0)
		x1 = mini(W, x1)
		y1 = mini(H, y1)
		if x0 >= x1 or y0 >= y1: return 0
		return sum[y1 * (W + 1) + x1] - sum[y0 * (W + 1) + x1] - sum[y1 * (W + 1) + x0] + sum[y0 * (W + 1) + x0]
	var x0 := anchor.x
	var y0 := anchor.y
	var x1 := anchor.x + 1
	var y1 := anchor.y + 1
	var have := 1
	while have < int(targets_[0]):
		# [gain, side, reach]: side 0 +x, 1 −x, 2 +y, 3 −y; reach how far that side is from the start cell (even gains
		# take the nearer side, so the base grows round it); null off the grid.
		var east = [count.call(x1, y0, x1 + 1, y1), 0, x1 - 1 - anchor.x] if x1 < W else null
		var west = [count.call(x0 - 1, y0, x0, y1), 1, anchor.x - x0] if x0 > 0 else null
		var south = [count.call(x0, y1, x1, y1 + 1), 2, y1 - 1 - anchor.y] if y1 < H else null
		var north = [count.call(x0, y0 - 1, x1, y0), 3, anchor.y - y0] if y0 > 0 else null
		var wide := x1 - x0 > y1 - y0
		var first = _pick(south, north) if wide else _pick(east, west)
		var second = _pick(east, west) if wide else _pick(south, north)
		var choice = second if first == null else (second if int(first[0]) == 0 and second != null and int(second[0]) > 0 else first)
		if choice == null: break
		match int(choice[1]):
			0: x1 += 1
			1: x0 -= 1
			2: y1 += 1
			3: y0 -= 1
		have += int(choice[0])
	var rects: Array = [Rect2i(x0, y0, x1 - x0, y1 - y0)]
	var wanted := int(targets_[0])
	for i in range(1, targets_.size()):
		if int(targets_[i]) <= 0: continue
		# The cells this one holds: the targets so far less the usable cells the zone has (the spare before counts, a
		# shortfall before is made up), at least 1.
		wanted += int(targets_[i])
		var target := maxi(1, wanted - have)
		var bx0 := W
		var by0 := H
		var bx1 := 0
		var by1 := 0
		for r: Rect2i in rects:
			bx0 = mini(bx0, r.position.x)
			by0 = mini(by0, r.position.y)
			bx1 = maxi(bx1, r.end.x)
			by1 = maxi(by1, r.end.y)
		var best := {}
		# At most three times the shortest length that could hold the step (longer is a strip off across the parcel).
		var longest := mini(maxi(W, H), 3 * ceili(float(target) / float(depth)))
		for length in range(1, longest + 1):
			for side in 4:   # +x, +y, −x, −y (the server's SIDES)
				var across := side == 0 or side == 2
				var along := H if across else W
				if length > along: continue
				for q: Rect2i in rects:
					# Against this rectangle's side, `depth` out, touching it along that side; on the grid, off the zone.
					var d0: int = [q.end.x, q.end.y, q.position.x - depth, q.position.y - depth][side]
					if d0 < 0 or d0 + depth > (W if across else H): continue
					var lo := q.position.y if across else q.position.x
					var hi := q.end.y if across else q.end.x
					for at in range(maxi(0, lo - length + 1), mini(along - length, hi - 1) + 1):
						var rect := Rect2i(d0, at, depth, length) if across else Rect2i(at, d0, length, depth)
						var overlaps := false
						for o: Rect2i in rects:
							if rect.intersects(o):
								overlaps = true
								break
						if overlaps: continue
						var cells: int = count.call(rect.position.x, rect.position.y, rect.end.x, rect.end.y)
						var w := maxi(bx1, rect.end.x) - mini(bx0, rect.position.x)
						var h := maxi(by1, rect.end.y) - mini(by0, rect.position.y)
						var option := {"rect": rect, "cells": cells, "key": [length, maxi(w, h), w * h, maxi(0, cells - target),
							absi(2 * at + length - lo - hi), side, d0, at]}
						if best.is_empty() or _better(option, best, target): best = option
			if not best.is_empty() and int(best.cells) >= target: break
		if not best.is_empty() and int(best.cells) > 0:
			rects.append(best.rect)
			have += int(best.cells)
	return rects

## SEN-C-793: the land's rectangles on a decoded parcel `data` (farm_data.gd; its core cells set the cap, as the server's
## geometry does) for a save `state` (its land_steps), with `path` the protected path (ParcelSpace.protected_path): the
## server's farm.ts landZoneOf. [] when the rules have no land. SEN-C-779: a bought second or third parcel (its save's
## `bought`) is open whole from the start: one base holding its `bought.cells`, no steps.
static func zone_of(land: Dictionary, data: Dictionary, path: Dictionary, state: Dictionary) -> Array:
	if land.is_empty() or not data.get("ok", false): return []
	var usable := {}
	for cell: Dictionary in data.cells:
		var at := Vector2i(int(cell.x), int(cell.y))
		if cell.zone == "core" and not path.has(at): usable[at] = true
	var bought = state.get("bought")
	var targets_ := [int(bought.cells)] if bought is Dictionary and not (bought as Dictionary).is_empty() \
		else targets(land, cap(land, int(data.counts.core)), steps_of(state))
	return zone(data.grid_size, usable, data.spawn, targets_, int(land.depth))

## SEN-C-793: zone_of's rectangles' core cells, as {Vector2i: true}: what `data.land_zone` holds (ParcelSpace.in_land) and
## the farm outlines; {} when the rules have no land.
static func zone_cells_of(land: Dictionary, data: Dictionary, path: Dictionary, state: Dictionary) -> Dictionary:
	return core_cells_in(zone_of(land, data, path, state), data)

## The core cells of `data` in the rectangles `rects`, as {Vector2i: true}.
static func core_cells_in(rects: Array, data: Dictionary) -> Dictionary:
	var core := {}
	for cell: Dictionary in data.get("cells", []):
		if cell.zone == "core": core[Vector2i(int(cell.x), int(cell.y))] = true
	return zone_cells(rects, core)

## Whether `cell` lies in the zone's rectangles.
static func in_zone(rects: Array, cell: Vector2i) -> bool:
	for r: Rect2i in rects:
		if r.has_point(cell): return true
	return false

## The zone's cells that are also in `cells` ({Vector2i: …}), as {Vector2i: true}: what the farm draws (its core part).
static func zone_cells(rects: Array, cells: Dictionary) -> Dictionary:
	var out := {}
	for r: Rect2i in rects:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				if cells.has(Vector2i(x, y)): out[Vector2i(x, y)] = true
	return out

static func _pick(a: Variant, b: Variant) -> Variant:
	if a == null: return b
	if b == null: return a
	return b if int(b[0]) > int(a[0]) or (int(b[0]) == int(a[0]) and int(b[2]) < int(a[2])) else a

## The server's `better`: holding the step's cells first; of two that do not, more cells; then the key in order.
static func _better(a: Dictionary, b: Dictionary, target: int) -> bool:
	var ra := int(a.cells) >= target
	var rb := int(b.cells) >= target
	if ra != rb: return ra
	if not ra and int(a.cells) != int(b.cells): return int(a.cells) > int(b.cells)
	for k in (a.key as Array).size():
		if a.key[k] != b.key[k]: return int(a.key[k]) < int(b.key[k])
	return false

## JavaScript's Math.round for the non-negative values here (.5 up).
static func _round(v: float) -> int:
	return int(floor(v + 0.5))

static func _whole(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) \
		and float(value) >= low and float(value) <= high
