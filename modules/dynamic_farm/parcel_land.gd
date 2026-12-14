extends RefCounted
## SEN-C-776 (final plan SEN-C-748 attachment-8902 §10, R29–R31): the land a parcel can use, the client copy of
## server/src/parcels/land.ts. Tilled cells and building footprints use it; it starts at the rules' `land.start` (120) and
## grows by a step a farm level from Lv2 to Lv8, bought at Scott's (`expand_land`). A parcel's cap is its core cells ×
## `core_ratio` (0.42), rounded to `round_to` (10), within `min`–`max` (240–600); `steps` are the median parcel's (cap 300)
## and scale by (cap − start) ÷ their cells for another size: cells rounded, the last step topping up to the cap, coins and
## materials by the step's own cells (a fixed price per cell). No geometry: `default_core` (717). The save's `land_steps`
## (absent: none) counts the steps bought on this parcel. A land count, not a drawn rectangle.

## The rules' `land` read with the server's bounds (land.ts parseLandRules): {} when absent, null when out of them.
static func parse(raw: Variant) -> Variant:
	if raw == null: return {}
	if not raw is Dictionary or not _whole(raw.get("start"), 1, 8192) or not _whole(raw.get("round_to"), 1, 1000) \
			or not _whole(raw.get("default_core"), 1, 8192) or not (raw.get("core_ratio") is float or raw.get("core_ratio") is int) \
			or not (float(raw.core_ratio) > 0.0 and float(raw.core_ratio) <= 1.0) or not raw.get("steps") is Array or raw.steps.size() > 32:
		return null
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
		"max": int(raw.max), "default_core": int(raw.default_core), "steps": steps}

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

## JavaScript's Math.round for the non-negative values here (.5 up).
static func _round(v: float) -> int:
	return int(floor(v + 0.5))

static func _whole(value: Variant, low: int, high: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) \
		and float(value) >= low and float(value) <= high
